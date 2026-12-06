import AppKit
import AppzPermissions
import AppzUI
import Combine
import SwiftUI

/// Cửa sổ Settings của Seek: cao theo nội dung, tự giãn khi danh sách folder thay đổi.
@MainActor
final class SettingsWindowController: AppzSettingsWindowController {
    private var folderRootsSubscription: AnyCancellable?

    init(settings: SeekSettings, hotKeyController: SeekHotKeyController, permissionCoordinator: PermissionCoordinator) {
        super.init(
            title: "Cài đặt Seek",
            sizing: .fittingContent,
            styleMask: [.titled, .closable]
        ) {
            SettingsView(settings: settings, hotKeyController: hotKeyController, permissionCoordinator: permissionCoordinator)
        }

        folderRootsSubscription = settings.$folderRoots
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.fitToContent()
                }
            }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
