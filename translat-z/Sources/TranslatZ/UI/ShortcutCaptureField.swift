import AppzHotKey
import SwiftUI

/// Ô ghi phím tắt trong Cài đặt: dùng `AppzShortcutRecorderField` chung, lưu dạng chuỗi (`storageString`).
/// Chỉ nhận tổ hợp có modifier (`isValidGlobalHotKey`) để global hotkey không chiếm phím gõ thường.
struct ShortcutCaptureField: View {
    @Binding var shortcutText: String

    var body: some View {
        AppzShortcutRecorderField(
            shortcut: Binding(
                get: { AppzShortcut.parse(shortcutText) },
                set: { newValue in
                    guard let newValue, newValue.isValidGlobalHotKey else { return }
                    shortcutText = newValue.storageString
                }
            ),
            placeholder: "Press shortcut"
        )
        .accessibilityLabel(String(localized: "accessibility.shortcutRecorder"))
        .accessibilityHint(String(localized: "accessibility.shortcutRecorder.help"))
    }
}
