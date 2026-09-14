import AppKit
import Carbon

public extension AppShortcut {
    init?(event: NSEvent) {
        let modifiers = event.modifierFlags.carbonHotKeyModifiers
        guard modifiers != 0 else {
            return nil
        }

        self.init(keyCode: UInt32(event.keyCode), modifiers: modifiers)
    }

    var storageString: String {
        var parts: [String] = []
        if modifiers & UInt32(cmdKey) != 0 {
            parts.append("cmd")
        }
        if modifiers & UInt32(optionKey) != 0 {
            parts.append("option")
        }
        if modifiers & UInt32(controlKey) != 0 {
            parts.append("control")
        }
        if modifiers & UInt32(shiftKey) != 0 {
            parts.append("shift")
        }
        parts.append(Self.keyNameForStorage(keyCode: keyCode))
        return parts.joined(separator: "+")
    }

    private static func keyNameForStorage(keyCode: UInt32) -> String {
        switch keyCode {
        case 49: return "space"
        default:
            let display = AppShortcut(keyCode: keyCode, modifiers: UInt32(optionKey)).displayString
            return display
                .replacingOccurrences(of: "⌥", with: "")
                .lowercased()
        }
    }
}

public extension NSEvent.ModifierFlags {
    var carbonHotKeyModifiers: UInt32 {
        var result: UInt32 = 0
        if contains(.command) {
            result |= UInt32(cmdKey)
        }
        if contains(.option) {
            result |= UInt32(optionKey)
        }
        if contains(.control) {
            result |= UInt32(controlKey)
        }
        if contains(.shift) {
            result |= UInt32(shiftKey)
        }
        return result
    }
}
