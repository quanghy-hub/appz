import AppKit
import AppzClipboard
import Foundation

public enum CapturedSelectionKind: Sendable {
    case text(String)
    case image(NSImage, Data?)
}

public struct CapturedSelection: Sendable {
    public let kind: CapturedSelectionKind
    public let sourceProcessIdentifier: pid_t?
}

public struct AccessibilityTextSelection: Sendable {
    public let text: String
    public let processIdentifier: pid_t
    public let selectedRangeLength: Int?
    /// True when the focused element is a secure text field; its text must never be
    /// captured (and the Cmd+C fallback must not run either).
    public let isSecureField: Bool

    public init(
        text: String,
        processIdentifier: pid_t,
        selectedRangeLength: Int?,
        isSecureField: Bool = false
    ) {
        self.text = text
        self.processIdentifier = processIdentifier
        self.selectedRangeLength = selectedRangeLength
        self.isSecureField = isSecureField
    }
}

@MainActor
public class SelectionManager {
    public static var activateApp: @MainActor (NSRunningApplication) -> Void = { app in
        if #available(macOS 14.0, *) {
            NSApplication.shared.yieldActivation(to: app)
            app.activate()
        } else {
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }

    public static var copySimulator: @MainActor () -> Void = {
        KeyboardShortcutSimulator.copy()
    }

    public static var pasteSimulator: @MainActor () -> Void = {
        KeyboardShortcutSimulator.paste()
    }

    public static var movePasteSimulator: @MainActor () -> Void = {
        KeyboardShortcutSimulator.movePaste()
    }

    public static var asyncScheduler: @MainActor (TimeInterval, @escaping () -> Void) -> Void = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    public static func captureSelection(
        pasteboard: NSPasteboard = .appGeneral,
        sourceProcessIdentifier: (@MainActor () -> pid_t?)? = nil,
        accessibilityCapture: (@MainActor () -> AccessibilityTextSelection?)? = nil,
        copySimulator: (@MainActor () -> Void)? = nil,
        sleeper: (@Sendable (UInt64) async throws -> Void)? = nil,
        clock: (@Sendable () -> Date)? = nil
    ) async -> CapturedSelection? {
        let sourcePID = sourceProcessIdentifier?() ?? NSWorkspace.shared.frontmostApplication?.processIdentifier

        let accessibilityResult = (accessibilityCapture != nil) ? accessibilityCapture!() : captureTextSelectionWithAccessibility()
        if let accessibilityResult {
            if accessibilityResult.isSecureField {
                return nil
            }
            if !accessibilityResult.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return CapturedSelection(kind: .text(accessibilityResult.text), sourceProcessIdentifier: sourcePID)
            }
            // Whitespace-only AX result: fall through to the Cmd+C fallback.
        }

        guard !Task.isCancelled else { return nil }

        let sleepFn = sleeper ?? { try await Task.sleep(nanoseconds: $0) }

        // Carbon fires as soon as Option+D is pressed. A short pause gives the
        // user time to release Option so the fallback copy event is plain Cmd+C.
        do {
            try await sleepFn(UIConstants.Timing.capturePrep)
        } catch {
            return nil
        }

        guard !Task.isCancelled else { return nil }

        // Snapshot immediately before clearing so a legit copy made during the prep
        // pause is part of what gets restored. If the snapshot cannot faithfully
        // restore the pasteboard, abort the borrow without touching it.
        let snapshot = PasteboardSnapshot(pasteboard: pasteboard)
        guard snapshot.isComplete else { return nil }

        pasteboard.clearContents()
        let copyStartChangeCount = pasteboard.changeCount
        var expectedChangeCount = copyStartChangeCount

        // 2. Simulate Command + C.
        let doCopy = copySimulator ?? Self.copySimulator
        doCopy()

        // 3. Wait for the pasteboard to change (up to 600ms).
        let now = clock ?? { Date() }
        let startTime = now()
        // Every exit past clearContents restores the snapshot only if nothing else
        // overwrote the clipboard after our borrowed copy.
        func finish(_ selection: CapturedSelection?) -> CapturedSelection? {
            snapshot.restoreIfUnchanged(expectedChangeCount: expectedChangeCount)
            return selection
        }

        var hasChanged = false
        while now().timeIntervalSince(startTime) < 0.6 {
            if Task.isCancelled {
                return finish(nil)
            }
            let currentCount = pasteboard.changeCount
            if currentCount != copyStartChangeCount {
                expectedChangeCount = currentCount
                hasChanged = true
                break
            }
            do {
                try await sleepFn(15_000_000) // Sleep 15ms.
            } catch {
                return finish(nil)
            }
        }

        guard !Task.isCancelled else { return finish(nil) }

        // Concealed/transient content (password managers, secure fields) must never
        // reach the translate panel: restore and report nothing.
        if hasChanged, Self.hasConcealedType(on: pasteboard) {
            return finish(nil)
        }

        let selectedText = hasChanged ? pasteboard.string(forType: .string) : nil
        let hasText = selectedText.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false
        let selectedImage = (hasChanged && !hasText) ? PasteboardImageReader.image(from: pasteboard) : nil

        // Wait briefly before restoring to avoid racing the source app's pasteboard read.
        do {
            try await sleepFn(50_000_000)
        } catch {
            return finish(nil)
        }

        guard !Task.isCancelled else { return finish(nil) }

        if hasText, let selectedText {
            return finish(CapturedSelection(kind: .text(selectedText), sourceProcessIdentifier: sourcePID))
        }

        if let imageSelection = selectedImage {
            return finish(CapturedSelection(kind: .image(imageSelection.image, imageSelection.data), sourceProcessIdentifier: sourcePID))
        }

        return finish(nil)
    }

    private static let concealedTypeIdentifiers: Set<String> = [
        "org.nspasteboard.ConcealedType",
        "org.nspasteboard.TransientType",
        "org.nspasteboard.AutoGeneratedType",
        "com.agilebits.onepassword",
        "de.petermaurer.TransientPasteboardType"
    ]

    static func hasConcealedType(on pasteboard: NSPasteboard) -> Bool {
        let pbTypes = pasteboard.types ?? []
        let itemTypes = pasteboard.pasteboardItems?.flatMap(\.types) ?? []
        let allTypes = Set((pbTypes + itemTypes).map(\.rawValue))
        return !allTypes.isDisjoint(with: concealedTypeIdentifiers)
    }

    public static func captureTextSelectionWithAccessibility(requireSelectedRange: Bool = false) -> AccessibilityTextSelection? {
        AccessibilitySelectionReader.captureSelectedText(requireSelectedRange: requireSelectedRange)
    }

    public static func pasteClipboard(
        into processIdentifier: pid_t?,
        activator: (@MainActor (NSRunningApplication) -> Void)? = nil,
        pasteSimulator: (@MainActor () -> Void)? = nil,
        asyncScheduler: (@MainActor (TimeInterval, @escaping () -> Void) -> Void)? = nil
    ) {
        let activationDelay: TimeInterval = 0.18
        let doPaste = pasteSimulator ?? Self.pasteSimulator
        let schedule = asyncScheduler ?? Self.asyncScheduler

        if let processIdentifier,
           let app = NSRunningApplication(processIdentifier: processIdentifier)
        {
            (activator ?? activateApp)(app)
            schedule(activationDelay) {
                doPaste()
            }
            return
        }

        schedule(activationDelay) {
            doPaste()
        }
    }

    public static func pasteClipboardAsMove(
        into processIdentifier: pid_t?,
        activator: (@MainActor (NSRunningApplication) -> Void)? = nil,
        movePasteSimulator: (@MainActor () -> Void)? = nil,
        asyncScheduler: (@MainActor (TimeInterval, @escaping () -> Void) -> Void)? = nil
    ) {
        let activationDelay: TimeInterval = 0.18
        let doMovePaste = movePasteSimulator ?? Self.movePasteSimulator
        let schedule = asyncScheduler ?? Self.asyncScheduler

        if let processIdentifier,
           let app = NSRunningApplication(processIdentifier: processIdentifier)
        {
            (activator ?? activateApp)(app)
            schedule(activationDelay) {
                doMovePaste()
            }
            return
        }

        schedule(activationDelay) {
            doMovePaste()
        }
    }
}
