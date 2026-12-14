import AppKit
import Carbon
import Foundation

/// Cấu trúc đại diện cho một tổ hợp phím tắt (Keyboard Shortcut) hoàn chỉnh, tương thích toàn bộ hệ sinh thái Appz.
///
/// Hai dạng biểu diễn văn bản:
/// - ``displayString``: hiển thị trên UI (`"⌃⌥⇧⌘fn A"`, `"⌘ Space"`).
/// - ``storageString``: chuỗi chuẩn hoá để lưu vào UserDefaults (`"control+option+shift+command+function+a"`).
///
/// Cả hai đều đọc lại được bằng ``parse(_:)``; token lạ trả `nil` thay vì bị bỏ qua (tránh shortcut sai lệch).
public struct AppzShortcut: Codable, Hashable, Sendable, CustomStringConvertible {
    /// Modifier đã chuẩn hoá theo thứ tự Control → Option → Shift → Command → Function, không trùng lặp.
    public var modifiers: [AppzKeyModifier]
    /// Mã phím ảo của macOS (`NSEvent.keyCode` / Carbon `virtualKey`).
    public var keyCode: UInt16
    /// Nhãn phím hiển thị (`"A"`, `"Space"`, `"Key(200)"`).
    public var keyLabel: String

    /// Chuẩn hóa thứ tự modifier: Control → Option → Shift → Command → Function, bỏ trùng lặp.
    public init(modifiers: [AppzKeyModifier], keyCode: UInt16, keyLabel: String) {
        // Chuẩn hóa thứ tự modifier: Control -> Option -> Shift -> Command -> Function
        let order: [AppzKeyModifier] = [.control, .option, .shift, .command, .function]
        let uniqueModifiers = Set(modifiers)
        self.modifiers = order.filter { uniqueModifiers.contains($0) }
        self.keyCode = keyCode
        self.keyLabel = keyLabel
    }

    private enum CodingKeys: String, CodingKey {
        case modifiers
        case keyCode
        case keyLabel
    }

    /// Decode khoan dung: modifier lạ bị bỏ riêng lẻ (không làm hỏng cả config cũ),
    /// trường thiếu nhận giá trị mặc định, và thứ tự modifier được chuẩn hoá lại.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let tokens = (try? container.decodeIfPresent([ModifierToken].self, forKey: .modifiers)) ?? []
        self.init(
            modifiers: tokens.compactMap(\.value),
            keyCode: (try? container.decodeIfPresent(UInt16.self, forKey: .keyCode)) ?? 0,
            keyLabel: (try? container.decodeIfPresent(String.self, forKey: .keyLabel)) ?? ""
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(modifiers, forKey: .modifiers)
        try container.encode(keyCode, forKey: .keyCode)
        try container.encode(keyLabel, forKey: .keyLabel)
    }

    /// Một token modifier đọc được từ JSON cũ; token lạ thành `nil` thay vì ném lỗi.
    private struct ModifierToken: Decodable {
        let value: AppzKeyModifier?

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            let raw = (try? container.decode(String.self)) ?? ""
            value = AppzKeyModifier(rawValue: raw)
        }
    }

    /// Khởi tạo từ một `NSEvent` keyDown (dùng trong event tap / recorder); `nil` với loại sự kiện khác.
    public init?(event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        let mods = event.modifierFlags.appzKeyModifiers
        let code = event.keyCode
        let label = AppzKeyNameResolver.label(for: code, charactersIgnoringModifiers: event.charactersIgnoringModifiers)
        self.init(modifiers: mods, keyCode: code, keyLabel: label)
    }

    /// Chuỗi hiển thị, giống ``displayString`` (để dùng `CustomStringConvertible`).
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
    /// Carbon modifier mask (bỏ qua `.function` vì Carbon không có flag tương ứng).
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

    /// Phân tích cú pháp chuỗi phím tắt thành `AppzShortcut`.
    /// Chấp nhận ký hiệu (`⌘⌥⌃⇧`), tên đầy đủ (`command`), alias (`cmd`, `alt`, `ctrl`), dấu `+`/khoảng trắng và
    /// token `Key(<n>)` do ``AppzKeyNameResolver`` sinh ra. Token lạ ⇒ `nil`.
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

        // Token lạ KHÔNG được bỏ qua: bỏ qua sẽ tạo shortcut sai lệch (mất phím). Trả nil thay vì đoán.
        var foundModifiers: [AppzKeyModifier] = []
        for token in tokens.dropLast() {
            guard let modifier = AppzKeyModifier(token: token) else { return nil }
            foundModifiers.append(modifier)
        }

        guard let keyCode = AppzKeyNameResolver.keyCode(for: keyToken) else {
            return nil
        }
        let label = AppzKeyNameResolver.label(for: keyCode, token: keyToken)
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

    /// Nhãn phím từ keyCode và ký tự gõ ra. Dùng bảng phím đặc biệt (Return, F1, mũi tên...); nếu không có
    /// ký tự nào thì trả `"Key(<keyCode>)"` để ``AppzShortcut/parse(_:)`` vẫn đọc lại được.
    public static func label(for keyCode: UInt16, charactersIgnoringModifiers: String?) -> String {
        if let label = specialKeyLabels[keyCode] {
            return label
        }
        // Phím keypad gõ ra cùng ký tự với bàn phím chính ("1", ".", "+"): phải nhãn riêng
        // `Key(<keyCode>)` để storage round-trip về đúng keyCode keypad thay vì phím chính.
        if isKeypadKeyCode(keyCode) {
            return rawKeyLabel(for: keyCode)
        }
        if let characters = charactersIgnoringModifiers, !characters.isEmpty {
            return characters.uppercased()
        }
        return rawKeyLabel(for: keyCode)
    }

    /// Keypad: 65...87 (`.` `*` `+` `/` enter `-` `=` và các chữ số 0-5) cộng 88/89/91/92 (chữ số 6-9).
    static func isKeypadKeyCode(_ keyCode: UInt16) -> Bool {
        (65 ... 87).contains(keyCode) || [88, 89, 91, 92].contains(keyCode)
    }

    /// Nhãn của một token đã parse. Giữ lại dạng `Key(<n>)` để `parse(storageString) == shortcut`.
    static func label(for keyCode: UInt16, token: String) -> String {
        if let label = specialKeyLabels[keyCode] {
            return label
        }
        if let rawKeyCode = rawKeyCode(fromToken: token) {
            return rawKeyLabel(for: rawKeyCode)
        }
        return label(for: keyCode, charactersIgnoringModifiers: token.uppercased())
    }

    /// Nhãn dự phòng khi phím không in ra ký tự và không nằm trong bảng phím đặc biệt.
    static func rawKeyLabel(for keyCode: UInt16) -> String {
        "Key(\(keyCode))"
    }

    /// Token dạng `Key(<n>)` (do `label(for:charactersIgnoringModifiers:)` sinh ra khi không có ký tự).
    static func rawKeyCode(fromToken token: String) -> UInt16? {
        let lowercased = token.lowercased()
        guard lowercased.hasPrefix("key("), lowercased.hasSuffix(")") else { return nil }
        return UInt16(lowercased.dropFirst(4).dropLast())
    }

    /// Tên phím (chữ thường) -> keyCode, gồm cả tên gọi khác ("enter", "esc", "←"...).
    /// Mọi nhãn trong `specialKeyLabels` phải có token tương ứng để `AppzShortcut.parse(storageString)`
    /// đọc lại được (internal để test round-trip quét toàn bộ bảng).
    static let keyCodesByToken: [String: UInt16] = [
        "return": 36,
        "enter": 36,
        "tab": 48,
        "space": 49,
        "delete": 51,
        "backspace": 51,
        "escape": 53,
        "esc": 53,
        "home": 115,
        "pageup": 116,
        "fwddelete": 117,
        "forwarddelete": 117,
        "end": 119,
        "pagedown": 121,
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

    /// Tên phím -> keyCode; chấp nhận thêm `Key(<n>)` do `label` sinh ra và token số (legacy) là keyCode thô.
    public static func keyCode(for token: String) -> UInt16? {
        let lowercased = token.lowercased()
        if let keyCode = keyCodesByToken[lowercased] {
            return keyCode
        }
        if let rawKeyCode = rawKeyCode(fromToken: lowercased) {
            return rawKeyCode
        }
        return UInt16(lowercased)
    }
}
