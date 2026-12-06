import AppKit
import AppzUI
import SwiftUI
import TapMouseCore

enum SettingsSection: Int {
    case mouse
    case trackpad
    case edge
    case tuning
    case about
}

enum SettingsDetailGroup: Int {
    case general
    case mouse
    case trackpad
    case backupRestore
}

/// Cửa sổ Settings của TapMouse: resizable, tối thiểu theo frame, lifecycle dùng chung từ AppzUI.
@MainActor
final class SettingsWindowController: AppzSettingsWindowController {
    private var viewModel: SettingsViewModel!

    init(
        config: AppConfig,
        actionRunner: ActionRunner,
        trackpadGestureController: TrackpadGestureController?,
        onChange: @escaping @MainActor (AppConfig) -> Void,
        onClose: @escaping @MainActor () -> Void
    ) {
        let viewModel = SettingsViewModel(
            config: config,
            actionRunner: actionRunner,
            trackpadGestureController: trackpadGestureController,
            onChange: onChange
        )
        self.viewModel = viewModel
        super.init(
            title: "TapMouse Settings",
            sizing: .fixed(NSSize(
                width: AppzPanelMetrics.standardSettingsWidth,
                height: AppzPanelMetrics.standardSettingsHeight
            )),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            // `minSize` là frame size (gồm titlebar); đừng mirror thành minHeight của SwiftUI.
            minSize: AppDelegateHelpers.defaultMinimumSettingsSize
        ) {
            SettingsView(viewModel: viewModel)
        }
        self.onClose = onClose
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateConfig(_ config: AppConfig) {
        viewModel.updateConfigSilently(config)
    }
}
