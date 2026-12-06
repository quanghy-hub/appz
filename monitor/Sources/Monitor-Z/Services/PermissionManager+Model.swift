import AppzFoundation
import Foundation

// MARK: - Permission model

/// The permissions Monitor-Z can actually consume.
///
/// `audioCapture` is Apple's System Audio Recording permission used by the Core Audio process taps in
/// `ProcessGainRenderer`. macOS groups it under the Screen & System Audio Recording privacy pane, but the app
/// never reads screen content or microphone input. There is no separate Screen Recording permission because no
/// screen pixels are captured.
enum MonitorPermission: String, CaseIterable, Identifiable, Sendable {
    case accessibility
    case appleEvents
    case audioCapture

    var id: String {
        rawValue
    }

    /// Only Accessibility is needed for the core app experience (media keys / music blocker). Apple Events and
    /// System Audio Recording gate optional features and degrade instead of blocking launch.
    var isRequired: Bool {
        self == .accessibility
    }

    /// System Audio Recording has no public preflight/request API: macOS shows the prompt the first time an
    /// aggregate device containing a Core Audio tap starts. The UI explains that instead of showing a dead button.
    var canRequestFromApp: Bool {
        self != .audioCapture
    }

    var title: String {
        switch self {
        case .accessibility:
            "Accessibility (Media Keys)"
        case .appleEvents:
            "Apple Events (Browser Tabs)"
        case .audioCapture:
            "System Audio Recording (Per-App Volume)"
        }
    }

    /// User-facing "why", shown by the onboarding card and the permission matrix.
    var explanation: String {
        switch self {
        case .accessibility:
            "Lets Monitor-Z receive the global Media Play key and pause Apple Music/iTunes when the music blocker is on."
        case .appleEvents:
            "Lets Monitor-Z read the playing Safari/Google Chrome tabs and change each tab's volume. Without it, app volume still works and browser-tab volume is switched off."
        case .audioCapture:
            "Lets the per-app volume mixer capture output through Core Audio process taps. macOS lists this under Screen & System Audio Recording; Monitor-Z never reads screen pixels or microphone input."
        }
    }

    /// Shown when the optional feature is unavailable because the permission is missing.
    var degradedExplanation: String {
        switch self {
        case .accessibility:
            "Media keys and the music blocker stay unavailable until Accessibility is granted."
        case .appleEvents:
            "Browser-tab volume is disabled. App volume and the rest of Monitor-Z keep working."
        case .audioCapture:
            "Per-app volume is unavailable. Interface speeds, CPU/RAM/battery, browser-tab volume, and the music blocker keep working."
        }
    }

    var systemImage: String {
        switch self {
        case .accessibility:
            "hand.point.up.braille.fill"
        case .appleEvents:
            "applescript.fill"
        case .audioCapture:
            "waveform.badge.mic"
        }
    }

    /// Deep link into the matching System Settings privacy pane.
    var settingsURL: URL {
        switch self {
        case .accessibility:
            SystemSettingsURLs.accessibility
        case .appleEvents:
            SystemSettingsURLs.automation
        case .audioCapture:
            // System Audio Recording lives in the Screen & System Audio Recording pane.
            SystemSettingsURLs.screenCapture
        }
    }

    /// Usage-description key that must exist in Info.plist for this permission, if Apple requires one.
    var usageDescriptionKey: String? {
        switch self {
        case .accessibility:
            nil
        case .appleEvents:
            "NSAppleEventsUsageDescription"
        case .audioCapture:
            "NSAudioCaptureUsageDescription"
        }
    }
}

/// Explicit permission state. `unknown` is used when the OS cannot tell us yet (for example, the Apple Events
/// target is not installed/resolvable), `notDetermined` when macOS will still show its prompt, `denied` when the
/// user (or MDM) has refused, and `granted` when the capability is available.
enum MonitorPermissionStatus: String, CaseIterable, Sendable {
    case unknown
    case notDetermined
    case granted
    case denied

    var isGranted: Bool {
        self == .granted
    }

    var needsAttention: Bool {
        self != .granted
    }

    var displayName: String {
        switch self {
        case .unknown:
            "Unknown"
        case .notDetermined:
            "Not requested"
        case .granted:
            "Granted"
        case .denied:
            "Not granted"
        }
    }
}
