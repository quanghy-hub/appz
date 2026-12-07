import AppKit
import ApplicationServices
import AppzFoundation
import AppzPermissions
import Combine
import CoreGraphics
import Foundation
import OSLog
import SwiftUI

// MARK: - PermissionManager

/// Centralized, testable permission model for Monitor-Z.
///
/// Launch flow: `preflight` every permission (no prompts). The onboarding card only appears when a required
/// permission is missing, and an OS prompt is requested only from an explicit button action. System Settings is
/// opened only through `openSettings(for:)`, which uses an injectable opener.
@MainActor
final class PermissionManager: ObservableObject {
    static let shared = PermissionManager()

    /// Shared AppzPermissions coordinator kept for the legacy permission window and the music-blocker callback.
    let coordinator: PermissionCoordinator

    static let accessibilityItem = PermissionItem(
        id: "accessibility",
        type: .accessibility,
        title: "Trợ năng (Phím media)",
        description: "Nhận phím Play media toàn cục và tạm dừng Apple Music/iTunes khi chặn nhạc đang bật.",
        iconSystemName: "hand.point.up.braille.fill",
        isRequired: true
    )

    static let automationItem = PermissionItem(
        id: "appleEvents",
        type: .automation(),
        title: "Apple Events (Tab trình duyệt)",
        description: "Đọc các tab Safari/Google Chrome đang phát và đổi âm lượng từng tab.",
        iconSystemName: "applescript.fill",
        isRequired: false
    )

    static let audioCaptureItem = PermissionItem(
        id: "audioCapture",
        type: .screenCapture,
        title: "Ghi âm thanh hệ thống (Âm lượng từng ứng dụng)",
        description: "Ghi âm thanh đầu ra qua các tap tiến trình Core Audio cho bộ trộn âm lượng từng ứng dụng.",
        iconSystemName: "waveform.badge.mic",
        isRequired: false
    )

    /// Backwards-compatible alias: the old code called this Screen Recording even though only audio is captured.
    static let screenCaptureItem = audioCaptureItem

    private let checker: any MonitorPermissionChecking
    private let settingsOpener: any SystemSettingsOpening

    @Published private(set) var statuses: [MonitorPermission: MonitorPermissionStatus]
    @Published private(set) var isMonitoring = false
    private(set) var lastCheckTime = Date.distantPast
    private(set) var lastRequestedPermission: MonitorPermission?

    private var monitoringTask: Task<Void, Never>?
    private var monitoringInterval: TimeInterval?

    /// Invoked when Accessibility transitions to granted. Kept as a plain callback so the music blocker can wire
    /// itself without knowing about the permission model.
    var onAccessibilityGranted: (() -> Void)?

    init(
        checker: any MonitorPermissionChecking = SystemMonitorPermissionChecker(),
        settingsOpener: any SystemSettingsOpening = LiveSystemSettingsOpener()
    ) {
        self.checker = checker
        self.settingsOpener = settingsOpener
        statuses = Dictionary(
            uniqueKeysWithValues: MonitorPermission.allCases.map { ($0, MonitorPermissionStatus.unknown) }
        )

        let appIdentity = AppIdentity(
            name: "Monitor-Z",
            subtitle: "Monitor-Z dùng Trợ năng cho phím media, Apple Events cho tab trình duyệt và Ghi âm thanh hệ thống cho bộ trộn âm lượng từng ứng dụng.",
            iconSystemName: "gauge.with.dots.needle.bottom.50percent",
            gradientColors: [Color.cyan.opacity(0.8), Color.blue.opacity(0.9)]
        )
        let opener = settingsOpener
        coordinator = PermissionCoordinator(
            appIdentity: appIdentity,
            items: [Self.accessibilityItem, Self.automationItem, Self.audioCaptureItem],
            checker: CoordinatorPermissionCheckerAdapter(checker: checker),
            openSystemSettings: { url in opener.open(url) }
        )
        // The new manager owns monitoring; stop the coordinator's launch loop to avoid duplicate polling.
        coordinator.stopMonitoring()
        coordinator.onPermissionsChanged = { [weak self] in
            self?.refresh(notifyIfChanged: true)
        }

        refresh(notifyIfChanged: false)

        // Detect a grant made while the menu is closed (for example for the music blocker) without prompting.
        if !AppInstanceGuard.isRunningTests, !missingRequired.isEmpty {
            startMonitoring(interval: 2.0)
        }
    }

    isolated deinit {
        monitoringTask?.cancel()
    }

    func status(for permission: MonitorPermission) -> MonitorPermissionStatus {
        statuses[permission] ?? .unknown
    }

    /// Preflights every permission. Never prompts and never opens System Settings.
    @discardableResult
    func refresh(notifyIfChanged: Bool = true) -> [MonitorPermission: MonitorPermissionStatus] {
        let previous = statuses
        var updated: [MonitorPermission: MonitorPermissionStatus] = [:]
        for permission in MonitorPermission.allCases {
            updated[permission] = checker.preflight(permission)
        }

        if updated != previous {
            statuses = updated
        }
        lastCheckTime = Date()

        if notifyIfChanged, previous[.accessibility] != .granted, updated[.accessibility] == .granted {
            onAccessibilityGranted?()
        }
        return updated
    }

    /// Explicit user action. Requests at most one OS prompt, then re-reads all statuses without prompting again.
    @discardableResult
    func request(_ permission: MonitorPermission) -> MonitorPermissionStatus {
        guard !status(for: permission).isGranted else { return .granted }

        lastRequestedPermission = permission
        let requested = checker.request(permission)

        var updated = statuses
        let previous = updated
        // The request result is authoritative for the permission the user acted on (a prompt can still be pending).
        updated[permission] = requested
        for other in MonitorPermission.allCases where other != permission {
            updated[other] = checker.preflight(other)
        }
        if updated != previous {
            statuses = updated
        }
        lastCheckTime = Date()

        if previous[.accessibility] != .granted, updated[.accessibility] == .granted {
            onAccessibilityGranted?()
        }
        return requested
    }

    func recheck() {
        refresh(notifyIfChanged: true)
    }

    /// Compatibility entry point used by the menu.
    @discardableResult
    func checkPermissions(notifyIfChanged: Bool = true) -> (accessibility: Bool, automation: Bool) {
        refresh(notifyIfChanged: notifyIfChanged)
        return (isAccessibilityGranted, isAutomationGranted)
    }

    func openSettings(for permission: MonitorPermission) {
        settingsOpener.open(permission.settingsURL)
    }

    func openAccessibilitySettings() {
        openSettings(for: .accessibility)
    }

    /// Poll preflight status (no prompts) so a grant made in System Settings is picked up without restarting.
    func startMonitoring(interval: TimeInterval = 0.8) {
        if monitoringTask != nil {
            guard let current = monitoringInterval, interval < current else { return }
            stopMonitoring()
        }

        let clamped = min(max(interval, 0.1), 3600)
        monitoringInterval = clamped
        isMonitoring = true
        monitoringTask = Task { [weak self] in
            let sleepNanoseconds = UInt64(clamped * 1_000_000_000)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNanoseconds)
                guard !Task.isCancelled, let self else { break }
                refresh(notifyIfChanged: true)
                if missingRequired.isEmpty {
                    break
                }
            }
            guard let self, !Task.isCancelled else { return }
            isMonitoring = false
            monitoringTask = nil
            monitoringInterval = nil
        }
    }

    func stopMonitoring() {
        monitoringTask?.cancel()
        monitoringTask = nil
        monitoringInterval = nil
        isMonitoring = false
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
