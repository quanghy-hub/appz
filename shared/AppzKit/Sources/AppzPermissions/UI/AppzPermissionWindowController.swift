import AppKit
import AppzUI
import SwiftUI

@MainActor
public class AppzPermissionWindowController: NSWindowController, NSWindowDelegate {
    private static var activeControllers: [ObjectIdentifier: AppzPermissionWindowController] = [:]

    public let coordinator: PermissionCoordinator
    private var onClose: (() -> Void)?
    /// Chỉ căn giữa ở lần hiện đầu tiên; hiện lại khi đang mở không nhảy vị trí cửa sổ.
    private var hasCentered = false

    public init(coordinator: PermissionCoordinator, onClose: (() -> Void)? = nil) {
        self.coordinator = coordinator
        self.onClose = onClose

        let window = NSWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: AppzPanelMetrics.permissionWindowWidth,
                height: AppzPanelMetrics.permissionWindowHeight
            ),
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

        super.init(window: window)
        window.delegate = self

        let permissionView = AppzPermissionView(coordinator: coordinator) { [weak self] in
            self?.close()
        }
        let hostingController = NSHostingController(rootView: permissionView)
        window.contentViewController = hostingController
    }

    @available(*, unavailable)
    public required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func show() {
        coordinator.startMonitoring(interval: 0.8)
        showWindow(nil)
        if !hasCentered {
            window?.center()
            hasCentered = true
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public static func show(coordinator: PermissionCoordinator, onClose: (() -> Void)? = nil) {
        let key = ObjectIdentifier(coordinator)
        if let existing = activeControllers[key] {
            // Đang hiện: nối callback mới vào onClose đã lưu thay vì vứt bỏ nó.
            if let onClose {
                let previous = existing.onClose
                existing.onClose = {
                    previous?()
                    onClose()
                }
            }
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

    public func windowWillClose(_: Notification) {
        // Còn thiếu quyền thì vẫn theo dõi (thưa hơn; coordinator tự dừng khi đủ quyền), để app nhận ra quyền
        // được cấp trong System Settings cả khi người dùng đã đóng cửa sổ này trước đó.
        coordinator.stopMonitoring()
        if coordinator.anyMissing {
            coordinator.startMonitoring(interval: 2.0)
        }
        let key = ObjectIdentifier(coordinator)
        AppzPermissionWindowController.activeControllers.removeValue(forKey: key)
        onClose?()
    }
}
