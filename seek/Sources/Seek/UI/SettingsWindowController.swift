import AppKit
import AppzPermissions
import AppzUI
import SwiftUI

/// Cửa sổ Settings của Seek: nội dung cuộn được, cửa sổ resize được với kích thước tối thiểu.
@MainActor
final class SettingsWindowController: AppzSettingsWindowController {
    init(settings: SeekSettings, hotKeyController: SeekHotKeyController, permissionCoordinator: PermissionCoordinator) {
        super.init(
            title: "Cài đặt Seek",
            sizing: .fixed(NSSize(width: 520, height: 640)),
            styleMask: [.titled, .closable, .resizable],
            minSize: NSSize(width: 440, height: 360)
        ) {
            SettingsView(settings: settings, hotKeyController: hotKeyController, permissionCoordinator: permissionCoordinator)
        }

        if let window, let visible = NSScreen.main?.visibleFrame {
            window.maxSize = NSSize(width: visible.width, height: visible.height)
            let size = window.contentRect(forFrameRect: window.frame).size
            if size.height > visible.height - 40 {
                window.setContentSize(NSSize(width: size.width, height: visible.height - 40))
            }
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
