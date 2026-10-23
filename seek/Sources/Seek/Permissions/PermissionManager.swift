import AppzPermissions
import Foundation
import SwiftUI

/// Centralized manager for macOS system permissions required by Seek.
/// Uses the shared AppzPermissions engine under the hood.
@MainActor
final class PermissionManager {
    static let shared = PermissionManager()

    let coordinator: PermissionCoordinator

    static let accessibilityItem = PermissionItem(
        id: "accessibility",
        type: .accessibility,
        title: "Trợ năng (Accessibility)",
        description: "Cho phép đổi ⌘V thành ⌃V trong Ghostty/Terminal khi clipboard chỉ có ảnh, để CLI dán được ảnh.",
        iconSystemName: "hand.raised.fill",
        isRequired: true
    )

    var isAccessibilityGranted: Bool {
        coordinator.isGranted(for: Self.accessibilityItem)
    }

    var onAccessibilityGranted: (() -> Void)? {
        get { coordinator.onAllRequiredGranted }
        set { coordinator.onAllRequiredGranted = newValue }
    }

    init() {
        let appIdentity = AppIdentity(
            name: "Seek",
            subtitle: "Để ⌘V dán được ảnh cho CLI trong terminal, vui lòng cấp quyền cho Seek.",
            iconSystemName: "magnifyingglass",
            gradientColors: [.blue, .teal]
        )
        coordinator = PermissionCoordinator(appIdentity: appIdentity, items: [Self.accessibilityItem])
    }

    func showPermissionsWindow() {
        AppzPermissionWindowController.show(coordinator: coordinator)
    }
}
