import AppzHotKey
import SwiftUI

/// Ô ghi phím tắt trong Cài đặt: dùng `AppzShortcutRecorderField` chung, lưu dạng chuỗi (`storageString`).
/// Chỉ nhận tổ hợp có modifier (`isValidGlobalHotKey`) để global hotkey không chiếm phím gõ thường.
struct ShortcutCaptureField: View {
    @Binding var shortcutText: String
    var allowsClearing: Bool = false

    var body: some View {
        AppzShortcutRecorderField(
            shortcut: Binding(
                get: { AppzShortcut.parse(shortcutText) },
                set: { newValue in
                    shortcutText = ShortcutBindingRule.nextText(
                        current: shortcutText,
                        recorderOutput: newValue,
                        allowsClearing: allowsClearing
                    )
                }
            ),
            placeholder: "Press shortcut"
        )
        .accessibilityLabel(String(localized: "accessibility.shortcutRecorder"))
        .accessibilityHint(String(localized: "accessibility.shortcutRecorder.help"))
    }
}
