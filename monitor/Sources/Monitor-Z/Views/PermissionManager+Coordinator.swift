import AppzPermissions
import SwiftUI

// MARK: - AppzPermissions coordinator factory (UI layer)

//
// Building `AppIdentity` is the only place `PermissionManager` needs a SwiftUI
// type (`Color` gradient). Isolated here so `Services/PermissionManager.swift`
// itself stays free of SwiftUI/AppKit imports.

@MainActor
extension PermissionManager {
    static func makeCoordinator(
        checker: any MonitorPermissionChecking,
        settingsOpener: any SystemSettingsOpening
    ) -> PermissionCoordinator {
        let appIdentity = AppIdentity(
            name: "Monitor-Z",
            subtitle: "Monitor-Z dùng Trợ năng cho phím media, Apple Events cho tab trình duyệt và Ghi âm thanh hệ thống cho bộ trộn âm lượng từng ứng dụng.",
            iconSystemName: "gauge.with.dots.needle.bottom.50percent",
            gradientColors: [Color.cyan.opacity(0.8), Color.blue.opacity(0.9)]
        )
        let opener = settingsOpener
        return PermissionCoordinator(
            appIdentity: appIdentity,
            items: [accessibilityItem, automationItem, audioCaptureItem],
            checker: CoordinatorPermissionCheckerAdapter(checker: checker),
            openSystemSettings: { url in opener.open(url) }
        )
    }
}

/// Bridges the new status model into AppzPermissions' boolean coordinator so the legacy window stays accurate.
private struct CoordinatorPermissionCheckerAdapter: PermissionChecking {
    let checker: any MonitorPermissionChecking

    func isGranted(for type: MacPermissionType) -> Bool {
        permission(for: type).map { checker.preflight($0).isGranted } ?? false
    }

    func request(for type: MacPermissionType) {
        guard let permission = permission(for: type) else { return }
        _ = checker.request(permission)
    }

    private func permission(for type: MacPermissionType) -> MonitorPermission? {
        switch type {
        case .accessibility:
            .accessibility
        case .automation:
            .appleEvents
        case .screenCapture:
            .audioCapture
        case .inputMonitoring:
            nil
        }
    }
}
