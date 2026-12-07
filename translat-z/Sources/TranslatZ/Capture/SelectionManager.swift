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

    public var hasConfirmedSelectedRange: Bool {
        guard let selectedRangeLength else { return false }
        return selectedRangeLength > 0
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

    public static func captureSelectedText(
        pasteboard: NSPasteboard = .appGeneral,
        sourceProcessIdentifier: (@MainActor () -> pid_t?)? = nil,
        accessibilityCapture: (@MainActor () -> AccessibilityTextSelection?)? = nil,
        copySimulator: (@MainActor () -> Void)? = nil,
        sleeper: (@Sendable (UInt64) async throws -> Void)? = nil,
        clock: (@Sendable () -> Date)? = nil
    ) async -> String? {
        if let selection = await captureSelection(
               pasteboard: pasteboard,
               sourceProcessIdentifier: sourceProcessIdentifier,
               accessibilityCapture: accessibilityCapture,
               copySimulator: copySimulator,
               sleeper: sleeper,
               clock: clock
           ),
           case let .text(text) = selection.kind
        {
            return text
        }

        return nil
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
        if let accessibilityResult, !accessibilityResult.text.isEmpty {
            return CapturedSelection(kind: .text(accessibilityResult.text), sourceProcessIdentifier: sourcePID)
        }

        let snapshot = PasteboardSnapshot(pasteboard: pasteboard)
        defer {
            snapshot.restore()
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

        pasteboard.clearContents()
        let copyStartChangeCount = pasteboard.changeCount

        // 2. Simulate Command + C.
        let doCopy = copySimulator ?? Self.copySimulator
        doCopy()

        // 3. Wait for the pasteboard to change (up to 600ms).
        let now = clock ?? { Date() }
        let startTime = now()
        var hasChanged = false
        while now().timeIntervalSince(startTime) < 0.6 {
            if Task.isCancelled {
                return nil
            }
            if pasteboard.changeCount != copyStartChangeCount {
                hasChanged = true
                break
            }
            do {
                try await sleepFn(15_000_000) // Sleep 15ms.
            } catch {
                return nil
            }
        }

        guard !Task.isCancelled else { return nil }

        let selectedText = hasChanged ? pasteboard.string(forType: .string) : nil
        let selectedImage = hasChanged ? PasteboardImageReader.image(from: pasteboard) : nil

        // Wait briefly before restoring to avoid racing the source app's pasteboard read.
        do {
            try await sleepFn(50_000_000)
        } catch {
            return nil
        }

        guard !Task.isCancelled else { return nil }

        if let selectedText,
           !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return CapturedSelection(kind: .text(selectedText), sourceProcessIdentifier: sourcePID)
        }

        if let imageSelection = selectedImage {
            return CapturedSelection(kind: .image(imageSelection.image, imageSelection.data), sourceProcessIdentifier: sourcePID)
        }

        return nil
    }

    public static func captureSelectedTextWithAccessibility(requireSelectedRange: Bool = false) -> String? {
        captureTextSelectionWithAccessibility(requireSelectedRange: requireSelectedRange)?.text
    }

    public static func captureTextSelectionWithAccessibility(requireSelectedRange: Bool = false) -> AccessibilityTextSelection? {
        AccessibilitySelectionReader.captureSelectedText(requireSelectedRange: requireSelectedRange)
    }

    public static func pasteText(
        _ text: String,
        into processIdentifier: pid_t?,
        clipboardManager: ClipboardManager? = nil,
        pasteboard: NSPasteboard = .appGeneral,
        activator: (@MainActor (NSRunningApplication) -> Void)? = nil,
        pasteSimulator: (@MainActor () -> Void)? = nil,
        asyncScheduler: (@MainActor (TimeInterval, @escaping () -> Void) -> Void)? = nil
    ) {
        if let clipboardManager {
            // Route through the manager so its changeCount tracking stays in sync and the watcher does not
            // re-add the text we just wrote (which would also drop the previous clipboard entry).
            clipboardManager.writeToClipboard(text)
        } else {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        }

        if let processIdentifier,
           let app = NSRunningApplication(processIdentifier: processIdentifier)
        {
            (activator ?? activateApp)(app)
        }

        let doPaste = pasteSimulator ?? Self.pasteSimulator
        let schedule = asyncScheduler ?? Self.asyncScheduler
        schedule(0.25) {
            doPaste()
        }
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

    public static func copyText(_ text: String, pasteboard: NSPasteboard = .appGeneral) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    public static func copyImage(_ image: NSImage, data: Data?, pasteboard: NSPasteboard = .appGeneral) {
        pasteboard.clearContents()
        if let data {
            pasteboard.setData(data, forType: .png)
        } else {
            pasteboard.writeObjects([image])
        }
    }
}
