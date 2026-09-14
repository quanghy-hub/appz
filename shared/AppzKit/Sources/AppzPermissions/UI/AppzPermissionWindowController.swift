import AppKit
import SwiftUI

@MainActor
public class AppzPermissionWindowController: NSWindowController, NSWindowDelegate {
    private static var activeControllers: [ObjectIdentifier: AppzPermissionWindowController] = [:]

    public let coordinator: PermissionCoordinator
    private let onClose: (() -> Void)?

    public init(coordinator: PermissionCoordinator, onClose: (() -> Void)? = nil) {
        self.coordinator = coordinator
        self.onClose = onClose

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 440),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Cấp quyền cho \(coordinator.appIdentity.name)"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.center()

        super.init(window: window)
        window.delegate = self

        let permissionView = AppzPermissionView(coordinator: coordinator) { [weak self] in
            self?.close()
        }
        let hostingController = NSHostingController(rootView: permissionView)
        window.contentViewController = hostingController
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func show() {
        coordinator.startMonitoring(interval: 0.8)
        showWindow(nil)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public static func show(coordinator: PermissionCoordinator, onClose: (() -> Void)? = nil) {
        let key = ObjectIdentifier(coordinator)
        if let existing = activeControllers[key] {
            existing.show()
            return
        }

        let controller = AppzPermissionWindowController(coordinator: coordinator) {
            activeControllers.removeValue(forKey: key)
            onClose?()
        }
        activeControllers[key] = controller
        controller.show()
    }

    public func windowWillClose(_ notification: Notification) {
        coordinator.stopMonitoring()
        let key = ObjectIdentifier(coordinator)
        AppzPermissionWindowController.activeControllers.removeValue(forKey: key)
        onClose?()
    }
}
