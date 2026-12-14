import Foundation

extension PermissionManager {
    /// Single seam the audio mixer uses to disable browser-tab volume gracefully instead of issuing one failing
    /// AppleScript per slider tick.
    /// Available when at least one browser's automation is granted/unknown; a single denied
    /// browser no longer disables the others.
    var isBrowserAudioAvailable: Bool {
        if !browserAutomationStatuses.isEmpty {
            return browserAutomationStatuses.values.contains { $0 == .granted || $0 == .unknown }
        }
        return switch status(for: .appleEvents) {
        case .granted, .unknown:
            true
        case .notDetermined, .denied:
            false
        }
    }

    /// Per-browser availability (Automation is granted per target app).
    func isBrowserAudioAvailable(forBundleIdentifier bundleIdentifier: String) -> Bool {
        switch browserAutomationStatuses[bundleIdentifier] ?? status(for: .appleEvents) {
        case .granted, .unknown:
            true
        case .notDetermined, .denied:
            false
        }
    }

    /// Per-app volume relies on Core Audio process taps (System Audio Recording).
    var isProcessAudioAvailable: Bool {
        // Without a public preflight API, only an explicit denial is known to disable the mixer. `.notDetermined`
        // means macOS will prompt on the first capture, so the feature is attempted rather than disabled up front.
        status(for: .audioCapture) != .denied
    }

    /// Required permissions that are still missing. Empty means the app is fully functional.
    var missingRequired: [MonitorPermission] {
        MonitorPermission.allCases.filter { $0.isRequired && !status(for: $0).isGranted }
    }

    var isAccessibilityGranted: Bool {
        status(for: .accessibility).isGranted
    }

    var isAutomationGranted: Bool {
        status(for: .appleEvents).isGranted
    }
}
