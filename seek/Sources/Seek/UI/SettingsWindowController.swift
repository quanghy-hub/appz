import AppKit
import AppzPermissions
import AppzUI
import SwiftUI

/// Cửa sổ Settings của Seek: dùng kích thước chuẩn dùng chung (`AppzPanelMetrics`),
/// nội dung cuộn được, cửa sổ resize được với kích thước tối thiểu dùng chung.
@MainActor
final class SettingsWindowController: AppzSettingsWindowController {
    init(settings: SeekSettings, hotKeyController: SeekHotKeyController, permissionCoordinator: PermissionCoordinator) {
        super.init(
            title: "Cài đặt Seek",
            sizing: .fixed(NSSize(
                width: AppzPanelMetrics.standardSettingsWidth,
                height: AppzPanelMetrics.standardSettingsHeight
            )),
            styleMask: [.titled, .closable, .resizable],
            minSize: NSSize(
                width: AppzPanelMetrics.standardSettingsMinWidth,
                height: AppzPanelMetrics.standardSettingsMinHeight
            )
        ) {
            SettingsView(settings: settings, hotKeyController: hotKeyController, permissionCoordinator: permissionCoordinator)
        }

        if let window, let visible = NSScreen.main?.visibleFrame {
            // Keep the whole window on screen: shrink to the visible height minus a margin
            // (two detail paddings) on short screens.
            let screenMargin = AppzSettingsMetrics.detailPadding * 2
            window.maxSize = NSSize(width: visible.width, height: visible.height)
            let size = window.contentRect(forFrameRect: window.frame).size
            if size.height > visible.height - screenMargin {
                window.setContentSize(NSSize(width: size.width, height: visible.height - screenMargin))
            }
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
