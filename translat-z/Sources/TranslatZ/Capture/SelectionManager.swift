import AppKit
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
    public static func captureSelectedText() async -> String? {
        if let selection = await captureSelection(),
           case let .text(text) = selection.kind
        {
            return text
        }

        return nil
    }

    public static func captureSelection() async -> CapturedSelection? {
        let sourcePID = NSWorkspace.shared.frontmostApplication?.processIdentifier

        if let selectedText = captureSelectedTextWithAccessibility() {
            return CapturedSelection(kind: .text(selectedText), sourceProcessIdentifier: sourcePID)
        }

        // Carbon fires as soon as Option+D is pressed. A short pause gives the
        // user time to release Option so the fallback copy event is plain Cmd+C.
        try? await Task.sleep(nanoseconds: 120_000_000)

        let pasteboard = NSPasteboard.general
        let snapshot = PasteboardSnapshot(pasteboard: pasteboard)
        defer {
            snapshot.restore()
        }

        pasteboard.clearContents()
        let copyStartChangeCount = pasteboard.changeCount

        // 2. Simulate Command + C.
        KeyboardShortcutSimulator.copy()

        // 3. Wait for the pasteboard to change (up to 600ms).
        let startTime = Date()
        var hasChanged = false
        while Date().timeIntervalSince(startTime) < 0.6 {
            if pasteboard.changeCount != copyStartChangeCount {
                hasChanged = true
                break
            }
            do {
                try await Task.sleep(nanoseconds: 15_000_000) // Sleep 15ms.
            } catch {
                break
            }
        }

        let selectedText = hasChanged ? pasteboard.string(forType: .string) : nil
        let selectedImage = hasChanged ? PasteboardImageReader.image(from: pasteboard) : nil

        // Wait briefly before restoring to avoid racing the source app's pasteboard read.
        try? await Task.sleep(nanoseconds: 50_000_000)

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

    public static func pasteText(_ text: String, into processIdentifier: pid_t?) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        if let processIdentifier,
           let app = NSRunningApplication(processIdentifier: processIdentifier)
        {
            if #available(macOS 14.0, *) {
                app.activate(options: [])
            } else {
                app.activate(options: [.activateIgnoringOtherApps])
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            KeyboardShortcutSimulator.paste()
        }
    }

    public static func pasteClipboard(into processIdentifier: pid_t?) {
        let activationDelay: TimeInterval = 0.18

        if let processIdentifier,
           let app = NSRunningApplication(processIdentifier: processIdentifier)
        {
            if #available(macOS 14.0, *) {
                app.activate(options: [])
            } else {
                app.activate(options: [.activateIgnoringOtherApps])
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + activationDelay) {
                KeyboardShortcutSimulator.paste()
            }
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + activationDelay) {
            KeyboardShortcutSimulator.paste()
        }
    }

    public static func pasteClipboardAsMove(into processIdentifier: pid_t?) {
        let activationDelay: TimeInterval = 0.18

        if let processIdentifier,
           let app = NSRunningApplication(processIdentifier: processIdentifier)
        {
            if #available(macOS 14.0, *) {
                app.activate(options: [])
            } else {
                app.activate(options: [.activateIgnoringOtherApps])
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + activationDelay) {
                KeyboardShortcutSimulator.movePaste()
            }
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + activationDelay) {
            KeyboardShortcutSimulator.movePaste()
        }
    }

    public static func copyText(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    public static func copyImage(_ image: NSImage, data: Data?) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let data {
            pasteboard.setData(data, forType: .png)
        } else {
            pasteboard.writeObjects([image])
        }
    }
}
