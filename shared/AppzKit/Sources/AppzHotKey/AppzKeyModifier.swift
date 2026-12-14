import AppKit
import Carbon
import Foundation

/// Chuẩn hóa các phím bổ trợ (Modifier keys) trên macOS cho hệ thống AppzKit.
public enum AppzKeyModifier: String, CaseIterable, Codable, Hashable, Sendable {
    case command
    case option
    case control
    case shift
    case function

    /// Ký hiệu chuẩn macOS (⌘, ⌥, ⌃, ⇧, fn). CoreSymbol "🌐" không dùng vì `fn` là dạng macOS hiển thị
    /// trên bàn phím Apple Silicon và cũng là token mà `AppzShortcut.parse` đọc lại được.
    public var symbol: String {
        switch self {
        case .command: "⌘"
        case .option: "⌥"
        case .control: "⌃"
        case .shift: "⇧"
        case .function: "fn"
        }
    }

    /// Tên hiển thị người dùng
    public var displayName: String {
        switch self {
        case .command: "Command"
        case .option: "Option"
        case .control: "Control"
        case .shift: "Shift"
        case .function: "Function"
        }
    }

    /// Token của `symbol`/`rawValue` -> modifier. Chấp nhận cả hai dạng để chuỗi do `displayString`
    /// ("⌘fn A") và `storageString` ("command+function+a") đều đọc lại được.
    public init?(token rawToken: String) {
        let token = rawToken.lowercased()
        switch token {
        case "fn", "🌐": self = .function; return
        case "⌘": self = .command; return
        case "⌥": self = .option; return
        case "⌃": self = .control; return
        case "⇧": self = .shift; return
        default: break
        }
        guard let modifier = AppzKeyModifier(rawValue: token) else { return nil }
        self = modifier
    }

    /// Carbon modifier flag tương ứng
    public var carbonFlag: UInt32 {
        switch self {
        case .command: UInt32(cmdKey)
        case .option: UInt32(optionKey)
        case .control: UInt32(controlKey)
        case .shift: UInt32(shiftKey)
        case .function: 0
        }
    }

    /// Modifier ứng với phím vật lý (keyCode trong `flagsChanged`), nếu có.
    public static func modifier(forKeyCode keyCode: UInt16) -> AppzKeyModifier? {
        switch keyCode {
        case 55, 54: .command
        case 59, 62: .control
        case 58, 61: .option
        case 56, 60: .shift
        case 63: .function
        default: nil
        }
    }
}

public extension NSEvent.ModifierFlags {
    /// Trích xuất danh sách `AppzKeyModifier` theo thứ tự hiển thị chuẩn của Apple: Control -> Option -> Shift -> Command
    var appzKeyModifiers: [AppzKeyModifier] {
        var modifiers: [AppzKeyModifier] = []
        if contains(.control) {
            modifiers.append(.control)
        }
        if contains(.option) {
            modifiers.append(.option)
        }
        if contains(.shift) {
            modifiers.append(.shift)
        }
        if contains(.command) {
            modifiers.append(.command)
        }
        if contains(.function) {
            modifiers.append(.function)
        }
        return modifiers
    }
}
