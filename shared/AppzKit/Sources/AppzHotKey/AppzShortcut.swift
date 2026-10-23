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
        if !str.isEmpty, !keyLabel.isEmpty {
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
    /// Nhãn của các phím không in ra ký tự (Return, mũi tên, F1...).
    private static let specialKeyLabels: [UInt16: String] = [
        36: "Return",
        48: "Tab",
        49: "Space",
        51: "Delete",
        53: "Esc",
        115: "Home",
        116: "PageUp",
        117: "FwdDelete",
        119: "End",
        121: "PageDown",
        122: "F1",
        120: "F2",
        99: "F3",
        118: "F4",
        96: "F5",
        97: "F6",
        98: "F7",
        100: "F8",
        101: "F9",
        109: "F10",
        103: "F11",
        111: "F12",
        123: "←",
        124: "→",
        125: "↓",
        126: "↑"
    ]

    public static func label(for keyCode: UInt16, charactersIgnoringModifiers: String?) -> String {
        if let label = specialKeyLabels[keyCode] {
            return label
        }
        if let characters = charactersIgnoringModifiers, !characters.isEmpty {
            return characters.uppercased()
        }
        return "Key(\(keyCode))"
    }

    /// Tên phím (chữ thường) -> keyCode, gồm cả tên gọi khác ("enter", "esc", "←"...).
    private static let keyCodesByToken: [String: UInt16] = [
        "return": 36,
        "enter": 36,
        "tab": 48,
        "space": 49,
        "delete": 51,
        "backspace": 51,
        "escape": 53,
        "esc": 53,
        "left": 123,
        "←": 123,
        "right": 124,
        "→": 124,
        "down": 125,
        "↓": 125,
        "up": 126,
        "↑": 126,
        "f1": 122,
        "f2": 120,
        "f3": 99,
        "f4": 118,
        "f5": 96,
        "f6": 97,
        "f7": 98,
        "f8": 100,
        "f9": 101,
        "f10": 109,
        "f11": 103,
        "f12": 111,
        "a": 0,
        "s": 1,
        "d": 2,
        "f": 3,
        "h": 4,
        "g": 5,
        "z": 6,
        "x": 7,
        "c": 8,
        "v": 9,
        "b": 11,
        "q": 12,
        "w": 13,
        "e": 14,
        "r": 15,
        "y": 16,
        "t": 17,
        "1": 18,
        "2": 19,
        "3": 20,
        "4": 21,
        "6": 22,
        "5": 23,
        "=": 24,
        "9": 25,
        "7": 26,
        "-": 27,
        "8": 28,
        "0": 29,
        "]": 30,
        "o": 31,
        "u": 32,
        "[": 33,
        "i": 34,
        "p": 35,
        "l": 37,
        "j": 38,
        "'": 39,
        "k": 40,
        ";": 41,
        "\\": 42,
        ",": 43,
        "/": 44,
        "n": 45,
        "m": 46,
        ".": 47,
        "`": 50
    ]

    /// Tên phím -> keyCode; token là số (không có trong bảng) thì coi là keyCode thô.
    public static func keyCode(for token: String) -> UInt16? {
        keyCodesByToken[token.lowercased()] ?? UInt16(token)
    }
}
