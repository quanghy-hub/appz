import AppzHotKey
import SwiftUI

/// Ô ghi phím tắt trong Cài đặt: dùng `AppzShortcutRecorderField` chung, lưu dạng chuỗi (`storageString`).
/// Chỉ nhận tổ hợp có modifier (`isValidGlobalHotKey`) để global hotkey không chiếm phím gõ thường.
struct ShortcutCaptureField: View {
    @Binding var shortcutText: String
    var allowsClearing: Bool = false
    /// Nhãn VoiceOver riêng cho từng phím tắt (tiêu đề hàng cài đặt); mặc định nhãn chung.
    var label: String?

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
            placeholder: L10n.string("settings.shortcut.placeholder")
        )
        .accessibilityLabel(label ?? L10n.string("accessibility.shortcutRecorder"))
        .accessibilityHint(L10n.string("accessibility.shortcutRecorder.help"))
    }
}
