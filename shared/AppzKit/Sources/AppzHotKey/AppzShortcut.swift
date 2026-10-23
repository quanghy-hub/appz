import AppKit
import Carbon
import Foundation

/// Cấu trúc đại diện cho một tổ hợp phím tắt (Keyboard Shortcut) hoàn chỉnh, tương thích toàn bộ hệ sinh thái Appz.
public struct AppzShortcut: Codable, Hashable, Sendable, CustomStringConvertible {
    public var modifiers: [AppzKeyModifier]
    public var keyCode: UInt16
    public var keyLabel: String

    public init(modifiers: [AppzKeyModifier], keyCode: UInt16, keyLabel: String) {
        // Chuẩn hóa thứ tự modifier: Control -> Option -> Shift -> Command -> Function
        let order: [AppzKeyModifier] = [.control, .option, .shift, .command, .function]
        let uniqueModifiers = Set(modifiers)
        self.modifiers = order.filter { uniqueModifiers.contains($0) }
        self.keyCode = keyCode
        self.keyLabel = keyLabel
    }

    public init?(event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        let mods = event.modifierFlags.appzKeyModifiers
        let code = event.keyCode
        let label = AppzKeyNameResolver.label(for: code, charactersIgnoringModifiers: event.charactersIgnoringModifiers)
        self.init(modifiers: mods, keyCode: code, keyLabel: label)
    }

    public var description: String {
        displayString
    }

    /// Ký hiệu phím hiển thị trên UI (Ví dụ: "⌘⌥P", "⌃Space", "⌘Return")
    public var displayString: String {
        var str = modifiers.map(\.symbol).joined()
        if !str.isEmpty && !keyLabel.isEmpty {
            str += " "
        }
        str += keyLabel
        return str
    }

    /// Chuỗi lưu trữ chuẩn hóa định dạng văn bản (Ví dụ: "cmd+option+p", "control+space")
    public var storageString: String {
        var parts = modifiers.map(\.rawValue)
        if !keyLabel.isEmpty {
            parts.append(keyLabel.lowercased())
        }
        return parts.joined(separator: "+")
    }

    /// Carbon modifier mask
    public var carbonModifiers: UInt32 {
        modifiers.reduce(0) { $0 | $1.carbonFlag }
    }

    /// Đăng ký được làm global hotkey mà không chiếm phím gõ thường: có phím thường và ít nhất một modifier
    /// Carbon nhận (fn không tính vì RegisterEventHotKey bỏ qua nó).
    public var isValidGlobalHotKey: Bool {
        !keyLabel.isEmpty && modifiers.contains { $0 != .function }
    }

    /// Đọc chuỗi phím tắt đã lưu thành global hotkey; nil nếu không parse được hoặc không `isValidGlobalHotKey`.
    public static func parseGlobalHotKey(_ rawValue: String) -> AppzShortcut? {
        parse(rawValue).flatMap { $0.isValidGlobalHotKey ? $0 : nil }
    }

    /// Phân tích cú pháp chuỗi phím tắt thành `AppzShortcut`
    public static func parse(_ rawValue: String) -> AppzShortcut? {
        let cleaned = rawValue
            .lowercased()
            .replacingOccurrences(of: "⌘", with: " command ")
            .replacingOccurrences(of: "cmd", with: " command ")
            .replacingOccurrences(of: "⌥", with: " option ")
            .replacingOccurrences(of: "alt", with: " option ")
            .replacingOccurrences(of: "⌃", with: " control ")
            .replacingOccurrences(of: "ctrl", with: " control ")
            .replacingOccurrences(of: "⇧", with: " shift ")
            .replacingOccurrences(of: "+", with: " ")

        let tokens = cleaned.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let keyToken = tokens.last else { return nil }

        var foundModifiers: [AppzKeyModifier] = []
        for token in tokens.dropLast() {
            if let mod = AppzKeyModifier(rawValue: token) {
                foundModifiers.append(mod)
            }
        }

        guard let keyCode = AppzKeyNameResolver.keyCode(for: keyToken) else {
            return nil
        }
        let label = AppzKeyNameResolver.label(for: keyCode, charactersIgnoringModifiers: keyToken.uppercased())
        return AppzShortcut(modifiers: foundModifiers, keyCode: keyCode, keyLabel: label)
    }
}

/// Tiện ích phân giải KeyCode và nhãn phím trên macOS
public enum AppzKeyNameResolver {
    public static func label(for keyCode: UInt16, charactersIgnoringModifiers: String?) -> String {
        switch keyCode {
        case 36: return "Return"
        case 48: return "Tab"
        case 49: return "Space"
        case 51: return "Delete"
        case 53: return "Esc"
        case 115: return "Home"
        case 116: return "PageUp"
        case 117: return "FwdDelete"
        case 119: return "End"
        case 121: return "PageDown"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default:
            if let characters = charactersIgnoringModifiers, !characters.isEmpty {
                return characters.uppercased()
            }
            return "Key(\(keyCode))"
        }
    }

    public static func keyCode(for token: String) -> UInt16? {
        switch token.lowercased() {
        case "return", "enter": return 36
        case "tab": return 48
        case "space": return 49
        case "delete", "backspace": return 51
        case "escape", "esc": return 53
        case "left", "←": return 123
        case "right", "→": return 124
        case "down", "↓": return 125
        case "up", "↑": return 126
        case "f1": return 122
        case "f2": return 120
        case "f3": return 99
        case "f4": return 118
        case "f5": return 96
        case "f6": return 97
        case "f7": return 98
        case "f8": return 100
        case "f9": return 101
        case "f10": return 109
        case "f11": return 103
        case "f12": return 111
        case "a": return 0
        case "s": return 1
        case "d": return 2
        case "f": return 3
        case "h": return 4
        case "g": return 5
        case "z": return 6
        case "x": return 7
        case "c": return 8
        case "v": return 9
        case "b": return 11
        case "q": return 12
        case "w": return 13
        case "e": return 14
        case "r": return 15
        case "y": return 16
        case "t": return 17
        case "1": return 18
        case "2": return 19
        case "3": return 20
        case "4": return 21
        case "6": return 22
        case "5": return 23
        case "=": return 24
        case "9": return 25
        case "7": return 26
        case "-": return 27
        case "8": return 28
        case "0": return 29
        case "]": return 30
        case "o": return 31
        case "u": return 32
        case "[": return 33
        case "i": return 34
        case "p": return 35
        case "l": return 37
        case "j": return 38
        case "'": return 39
        case "k": return 40
        case ";": return 41
        case "\\": return 42
        case ",": return 43
        case "/": return 44
        case "n": return 45
        case "m": return 46
        case ".": return 47
        case "`": return 50
        default:
            if let num = UInt16(token) {
                return num
            }
            return nil
        }
    }
}
