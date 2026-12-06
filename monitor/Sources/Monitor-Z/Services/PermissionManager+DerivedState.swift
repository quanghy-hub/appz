import Foundation

extension PermissionManager {
    /// Single seam the audio mixer uses to disable browser-tab volume gracefully instead of issuing one failing
    /// AppleScript per slider tick.
    var isBrowserAudioAvailable: Bool {
        switch status(for: .appleEvents) {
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

    var browserAudioDegradedReason: String? {
        guard !isBrowserAudioAvailable else { return nil }
        return MonitorPermission.appleEvents.degradedExplanation
    }

    var processAudioDegradedReason: String? {
        guard !isProcessAudioAvailable else { return nil }
        return MonitorPermission.audioCapture.degradedExplanation
    }

    /// Required permissions that are still missing. Empty means the app is fully functional.
    var missingRequired: [MonitorPermission] {
        MonitorPermission.allCases.filter { $0.isRequired && !status(for: $0).isGranted }
    }

    /// Every missing permission, required and optional, for the full permission matrix.
    var missingPermissions: [MonitorPermission] {
        MonitorPermission.allCases.filter { !status(for: $0).isGranted }
    }

    var allRequiredGranted: Bool {
        missingRequired.isEmpty
    }

    var isAccessibilityGranted: Bool {
        status(for: .accessibility).isGranted
    }

    var isAutomationGranted: Bool {
        status(for: .appleEvents).isGranted
    }

    var isAudioCaptureGranted: Bool {
        status(for: .audioCapture).isGranted
    }

    /// Old name retained for source compatibility.
    var isScreenCaptureGranted: Bool {
        isAudioCaptureGranted
    }
}
