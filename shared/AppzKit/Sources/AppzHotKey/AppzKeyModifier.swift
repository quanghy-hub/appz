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

    /// Ký hiệu chuẩn macOS (⌘, ⌥, ⌃, ⇧, 🌐)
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

    /// NSEvent.ModifierFlags tương ứng
    public var nsEventFlag: NSEvent.ModifierFlags {
        switch self {
        case .command: .command
        case .option: .option
        case .control: .control
        case .shift: .shift
        case .function: .function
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
