import AppKit
import AppzPermissions
import Combine
import SwiftUI

@MainActor
final class SettingsWindowController {
    private let settings: SeekSettings
    private let hotKeyController: SeekHotKeyController
    private let permissionCoordinator: PermissionCoordinator
    private var window: NSWindow?
    private var folderRootsSubscription: AnyCancellable?

    init(settings: SeekSettings, hotKeyController: SeekHotKeyController, permissionCoordinator: PermissionCoordinator) {
        self.settings = settings
        self.hotKeyController = hotKeyController
        self.permissionCoordinator = permissionCoordinator

        folderRootsSubscription = settings.$folderRoots
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, let win = window, let hostingView = win.contentView else { return }
                DispatchQueue.main.async {
                    let fitting = hostingView.fittingSize
                    guard fitting.height > 0, fitting.width > 0 else { return }
                    var frame = win.frame
                    let currentContent = win.contentRect(forFrameRect: frame).size
                    let deltaH = fitting.height - currentContent.height
                    guard abs(deltaH) > 0.5 else { return }
                    frame.origin.y -= deltaH
                    frame.size.height += deltaH
                    win.setFrame(frame, display: true, animate: true)
                }
            }
    }

    func show() {
        if window == nil {
            window = makeWindow()
        } else if let win = window {
            if let hostingView = win.contentView {
                let fitting = hostingView.fittingSize
                if fitting.height > 0, fitting.width > 0 {
                    win.setContentSize(fitting)
                }
            }
            if !Self.isWindowReachable(frame: win.frame, visibleFrames: NSScreen.screens.map(\.visibleFrame)) {
                win.center()
            }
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
