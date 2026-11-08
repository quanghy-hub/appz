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
        } else if let win = window,
                  !Self.isWindowReachable(frame: win.frame, visibleFrames: NSScreen.screens.map(\.visibleFrame))
        {
            win.center()
        }
        NSApplication.shared.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Pure reachability check (testable without AppKit display)

    /// Returns `true` when `frame` overlaps any of the given visible frames by at least `minimumArea` points².
    /// A window dragged fully off every screen (or onto a screen that was later disconnected) returns `false`.
    nonisolated static func isWindowReachable(
        frame: CGRect,
        visibleFrames: [CGRect],
        minimumArea: CGFloat = 100
    ) -> Bool {
        for visible in visibleFrames {
            let intersection = frame.intersection(visible)
            guard !intersection.isNull else { continue }
            if intersection.width * intersection.height >= minimumArea {
                return true
            }
        }
        return false
    }

    // MARK: - Private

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
