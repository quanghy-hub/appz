import AppKit
import SwiftUI

/// Keyboard commands understood by the clipboard panel.
enum ClipboardPanelKeyCommand: Equatable {
    case moveFocus(by: Int)
    case pasteFocused
    case pasteFocusedPlain
    case copyFocused
    case previewFocused
    case toggleSelection(at: Int)
    case focusSearch
    case close
}

/// Maps raw key events to panel commands. Pure so the shortcuts are testable without a window.
enum ClipboardPanelKeyboard {
    static func command(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags,
        isEditingSearch: Bool,
        hasMarkedText: Bool = false
    ) -> ClipboardPanelKeyCommand? {
        let flags = modifiers.intersection(.deviceIndependentFlagsMask)
        let hasCommand = flags.contains(.command)

        switch keyCode {
        case 126: return .moveFocus(by: -1) // up arrow
        case 125: return .moveFocus(by: 1) // down arrow
        case 36, 76: // return / keypad enter (⌘ = dán plain text)
            return hasMarkedText ? nil : (hasCommand ? .pasteFocusedPlain : .pasteFocused)
        case 53: return .close // escape
        case 3 where hasCommand: return .focusSearch // cmd+f
        case 8 where hasCommand && !isEditingSearch: return .copyFocused // cmd+c: copy, giữ panel
        case 49 where !isEditingSearch && !hasCommand && !hasMarkedText: return .previewFocused // space
        default: break
        }

        // While typing in the search field, printable keys (including 1-9) belong to the field.
        guard !isEditingSearch, !hasCommand, !flags.contains(.option), !flags.contains(.control) else {
            return nil
        }
        if let digit = digit(for: keyCode) {
            return .toggleSelection(at: digit - 1)
        }
        return nil
    }

    /// Physical number-row key codes, independent of keyboard layout and modifiers.
    private static func digit(for keyCode: UInt16) -> Int? {
        switch keyCode {
        case 18: 1
        case 19: 2
        case 20: 3
        case 21: 4
        case 23: 5
        case 22: 6
        case 26: 7
        case 28: 8
        case 25: 9
        default: nil
        }
    }
}

/// Installs a local key monitor scoped to the panel window and tears it down with the view.
struct PanelKeyMonitor: NSViewRepresentable {
    let handler: (NSEvent) -> Bool

    func makeNSView(context _: Context) -> PanelKeyMonitorView {
        PanelKeyMonitorView(handler: handler)
    }

    func updateNSView(_ nsView: PanelKeyMonitorView, context _: Context) {
        nsView.handler = handler
    }
}

final class PanelKeyMonitorView: NSView {
    var handler: ((NSEvent) -> Bool)?
    private var monitor: Any?

    init(handler: @escaping (NSEvent) -> Bool) {
        self.handler = handler
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            removeMonitor()
        } else {
            installMonitor()
        }
    }

    private func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window, event.window === window else { return event }
            return handler?(event) == true ? nil : event
        }
    }

    private func removeMonitor() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }
}
