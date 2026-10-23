import AppKit
import AppzPermissions
import SwiftUI

@MainActor
final class SettingsWindowController {
    private let settings: SeekSettings
    private let hotKeyController: SeekHotKeyController
    private let permissionCoordinator: PermissionCoordinator
    private var window: NSWindow?

    init(settings: SeekSettings, hotKeyController: SeekHotKeyController, permissionCoordinator: PermissionCoordinator) {
        self.settings = settings
        self.hotKeyController = hotKeyController
        self.permissionCoordinator = permissionCoordinator
    }

    func show() {
        if window == nil {
            window = makeWindow()
        }
        NSApplication.shared.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let hostingView = NSHostingView(
            rootView: SettingsView(settings: settings, hotKeyController: hotKeyController, permissionCoordinator: permissionCoordinator)
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: hostingView.fittingSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Cài đặt Seek"
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.center()
        return window
    }
}
