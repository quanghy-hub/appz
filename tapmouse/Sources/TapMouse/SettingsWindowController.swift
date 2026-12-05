import AppKit
import AppzUI
import SwiftUI
import TapMouseCore

enum SettingsSection: Int {
    case mouse
    case trackpad
    case edge
    case tuning
}

enum SettingsDetailGroup: Int {
    case general
    case mouse
    case trackpad
    case backupRestore
}

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private var viewModel: SettingsViewModel!
    private let onClose: @MainActor () -> Void

    init(
        config: AppConfig,
        actionRunner: ActionRunner,
        trackpadGestureController: TrackpadGestureController?,
        onChange: @escaping @MainActor (AppConfig) -> Void,
        onClose: @escaping @MainActor () -> Void
    ) {
        self.onClose = onClose

        let window = NSWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: AppzPanelMetrics.standardSettingsWidth,
                height: AppzPanelMetrics.standardSettingsHeight
            ),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "TapMouse Settings"
        // `minSize` is a frame size (titlebar included); the content area is shorter than this by
        // the titlebar height. Keep it that way and never mirror it as a SwiftUI minHeight.
        window.minSize = AppDelegateHelpers.defaultMinimumSettingsSize
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        window.delegate = self

        viewModel = SettingsViewModel(
            config: config,
            actionRunner: actionRunner,
            trackpadGestureController: trackpadGestureController,
            onChange: onChange
        )

        let settingsView = SettingsView(viewModel: self.viewModel)
        let hostingController = NSHostingController(rootView: settingsView)
        window.contentViewController = hostingController
    }

    func windowWillClose(_: Notification) {
        onClose()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateConfig(_ config: AppConfig) {
        viewModel.updateConfigSilently(config)
    }
}
