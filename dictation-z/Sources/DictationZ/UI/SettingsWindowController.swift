import AppKit
import AppzUI
import SwiftUI

/// Cửa sổ Settings của Dictation-Z: resizable, tối thiểu theo số đo chung, dùng lifecycle từ AppzUI.
///
/// Kích thước khai báo **một lần** ở đây (`AppzPanelMetrics`): view nội dung chỉ giãn theo cửa sổ,
/// không tự đặt width/height cố định nữa.
@MainActor
final class SettingsWindowController: AppzSettingsWindowController {
    /// Kích thước mở lần đầu: rộng chuẩn của Cài đặt trong hệ sinh thái Appz.
    static let initialSize = NSSize(
        width: AppzPanelMetrics.standardSettingsWidth,
        height: AppzPanelMetrics.standardSettingsHeight
    )

    /// Kích thước nhỏ nhất (frame, đã gồm titlebar) — không cho kéo nhỏ hơn nội dung.
    static let minimumSize = NSSize(
        width: AppzPanelMetrics.standardSettingsMinWidth,
        height: AppzPanelMetrics.standardSettingsMinHeight
    )

    init(preferences: DictationPreferences, permissions: DictationPermissions) {
        super.init(
            title: "Dictation-Z",
            sizing: .fixed(Self.initialSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            minSize: Self.minimumSize
        ) {
            SettingsView(preferences: preferences, permissions: permissions)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
