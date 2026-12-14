import AppKit
import AppzFoundation
import Combine
import Foundation

// MARK: - PermissionManager

/// Centralized, testable permission model for Monitor-Z.
///
/// Launch flow: `preflight` every permission (no prompts). The onboarding card only appears when a required
/// permission is missing, and an OS prompt is requested only from an explicit button action. System Settings is
/// opened only through `openSettings(for:)`, which uses an injectable opener.
@MainActor
final class PermissionManager: ObservableObject {
    private let checker: any MonitorPermissionChecking
    private let settingsOpener: any SystemSettingsOpening

    @Published private(set) var statuses: [MonitorPermission: MonitorPermissionStatus]
    /// Per-browser Apple Events states (Automation is per target app, not one global grant).
    @Published private(set) var browserAutomationStatuses: [String: MonitorPermissionStatus] = [:]
    /// Token for the activation-refresh observer; removed in deinit.
    private var activationObserver: NSObjectProtocol?

    private var monitoringTask: Task<Void, Never>?
    private var monitoringInterval: TimeInterval?

    /// Invoked when Accessibility transitions to granted. Kept as a plain callback so the music blocker can wire
    /// itself without knowing about the permission model.
    var onAccessibilityGranted: (() -> Void)?
    /// Invoked on a transition into `.denied` (revoked while running), so dependents can stop.
    var onAccessibilityDenied: (() -> Void)?

    init(
        checker: any MonitorPermissionChecking = SystemMonitorPermissionChecker(),
        settingsOpener: any SystemSettingsOpening = LiveSystemSettingsOpener()
    ) {
        self.checker = checker
        self.settingsOpener = settingsOpener
        statuses = Dictionary(
            uniqueKeysWithValues: MonitorPermission.allCases.map { ($0, MonitorPermissionStatus.unknown) }
        )

        refresh(notifyIfChanged: false)

        // Refresh (preflight only, no prompts) whenever the app becomes active, so a grant made in
        // System Settings while the menu was closed is picked up without polling.
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            _ = self?.refresh(notifyIfChanged: true)
        }

        // Detect a grant made while the menu is closed (for example for the music blocker) without prompting.
        if !AppInstanceGuard.isRunningTests, !missingRequired.isEmpty {
            startMonitoring(interval: 2.0)
        }
    }

    isolated deinit {
        monitoringTask?.cancel()
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
    }

    func status(for permission: MonitorPermission) -> MonitorPermissionStatus {
        statuses[permission] ?? .unknown
    }

    /// Preflights every permission. Never prompts and never opens System Settings.
    @discardableResult
    func refresh(notifyIfChanged: Bool = true) -> [MonitorPermission: MonitorPermissionStatus] {
        var updated: [MonitorPermission: MonitorPermissionStatus] = [:]
        for permission in MonitorPermission.allCases {
            updated[permission] = checker.preflight(permission)
        }
        apply(
            statuses: updated,
            notifyIfChanged: notifyIfChanged,
            browserAutomationStatuses: checker.browserAutomationStatuses()
        )
        return updated
    }

    /// Single status-application path for refresh/request/polling: stores changed statuses and fires
    /// the accessibility-granted callback only on a transition into `.granted`, and the denied
    /// callback (plus a monitoring restart, so a later re-grant is noticed) on a transition
    /// into `.denied`.
    private func apply(
        statuses updated: [MonitorPermission: MonitorPermissionStatus],
        notifyIfChanged: Bool,
        browserAutomationStatuses updatedBrowsers: [String: MonitorPermissionStatus]? = nil
    ) {
        let previous = statuses
        if updated != previous {
            statuses = updated
        }
        if let updatedBrowsers, updatedBrowsers != browserAutomationStatuses {
            browserAutomationStatuses = updatedBrowsers
        }
        if notifyIfChanged, previous[.accessibility] != .granted, updated[.accessibility] == .granted {
            onAccessibilityGranted?()
        }
        if notifyIfChanged, previous[.accessibility] != .denied, updated[.accessibility] == .denied {
            onAccessibilityDenied?()
            if !AppInstanceGuard.isRunningTests, !missingRequired.isEmpty {
                startMonitoring(interval: 2.0)
            }
        }
    }

    /// Accessibility-only preflight used by the monitoring loop: the loop exists solely to notice a
    /// grant of a missing required permission, so it must not re-preflight Apple Events every tick.
    private func refreshAccessibilityOnly() {
        guard !missingRequired.isEmpty else { return }
        var updated = statuses
        updated[.accessibility] = checker.preflight(.accessibility)
        apply(statuses: updated, notifyIfChanged: true)
    }

    /// Explicit user action. Requests at most one OS prompt, then re-reads all statuses without prompting again.
    @discardableResult
    func request(_ permission: MonitorPermission) -> MonitorPermissionStatus {
        guard !status(for: permission).isGranted else { return .granted }

        let requested = checker.request(permission)

        var updated = statuses
        // The request result is authoritative for the permission the user acted on (a prompt can still be pending).
        updated[permission] = requested
        for other in MonitorPermission.allCases where other != permission {
            updated[other] = checker.preflight(other)
        }
        apply(
            statuses: updated,
            notifyIfChanged: true,
            browserAutomationStatuses: checker.browserAutomationStatuses()
        )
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

    /// Poll preflight status (no prompts) so a grant made in System Settings is picked up without restarting.
    func startMonitoring(interval: TimeInterval = 0.8) {
        if monitoringTask != nil {
            guard let current = monitoringInterval, interval < current else { return }
            stopMonitoring()
        }

        let clamped = min(max(interval, 0.1), 3600)
        monitoringInterval = clamped
        monitoringTask = Task { [weak self] in
            let sleepNanoseconds = UInt64(clamped * 1_000_000_000)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNanoseconds)
                guard !Task.isCancelled, let self else { break }
                refreshAccessibilityOnly()
                if missingRequired.isEmpty {
                    break
                }
            }
            guard let self, !Task.isCancelled else { return }
            monitoringTask = nil
            monitoringInterval = nil
        }
    }

    func stopMonitoring() {
        monitoringTask?.cancel()
        monitoringTask = nil
        monitoringInterval = nil
    }
}
