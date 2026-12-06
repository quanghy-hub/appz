import AppzHotKey
import Foundation

/// Hành vi riêng của TapMouse cho `AppzShortcut` (kiểu phím tắt dùng chung của AppzKit).
///
/// `AppzShortcut` giữ nguyên JSON `{modifiers, keyCode, keyLabel}` nên config đang lưu của người dùng
/// vẫn đọc được; phần dưới chỉ bổ sung hai quy ước mà TapMouse cần:
/// - Phím mũi tên luôn đi kèm `.function` (macOS gửi Ctrl+Cmd+↑ cho Mission Control, Ctrl+↑ cho App Exposé…).
/// - `isModifierOnly` để biết phím tắt chỉ gồm modifier (phải post bằng `.flagsChanged`).
public extension AppzShortcut {
    /// Khởi tạo phím tắt theo quy ước TapMouse: tự thêm `.function` cho phím điều hướng.
    ///
    /// Dùng factory này ở mọi chỗ tạo shortcut trong TapMouse thay vì `init` thô, để hành vi
    /// không phụ thuộc vào việc `AppzShortcut` có tự chuẩn hoá hay không.
    static func tapMouse(modifiers: [AppzKeyModifier], keyCode: UInt16, keyLabel: String) -> AppzShortcut {
        AppzShortcut(
            modifiers: tapMouseModifiersIncludingFunctionIfNeeded(modifiers, keyCode: keyCode, keyLabel: keyLabel),
            keyCode: keyCode,
            keyLabel: keyLabel
        )
    }

    /// Chuẩn hoá shortcut vừa decode từ config cũ: bản trước không lưu `.function` cho phím mũi tên,
    /// nên phải thêm lại để hành vi giống hệt lúc ghi config.
    var arrowNormalized: AppzShortcut {
        AppzShortcut.tapMouse(modifiers: modifiers, keyCode: keyCode, keyLabel: keyLabel)
    }

    /// `true` khi phím tắt chỉ gồm modifier (không có phím thường).
    var isModifierOnly: Bool {
        !modifiers.isEmpty && keyLabel.isEmpty
    }

    private static func tapMouseModifiersIncludingFunctionIfNeeded(
        _ modifiers: [AppzKeyModifier],
        keyCode: UInt16,
        keyLabel: String
    ) -> [AppzKeyModifier] {
        guard isArrowNavigationKey(keyCode: keyCode, keyLabel: keyLabel) else {
            return modifiers
        }

        return modifiers + [.function]
    }

    private static func isArrowNavigationKey(keyCode: UInt16, keyLabel: String) -> Bool {
        if (123 ... 126).contains(keyCode) {
            return true
        }

        switch keyLabel.lowercased() {
        case "up", "down", "left", "right", "↑", "↓", "←", "→":
            return true
        default:
            return false
        }
    }
}
