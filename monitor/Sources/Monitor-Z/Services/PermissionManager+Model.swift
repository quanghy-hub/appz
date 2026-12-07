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
            "Trợ năng (Phím media)"
        case .appleEvents:
            "Apple Events (Tab trình duyệt)"
        case .audioCapture:
            "Ghi âm thanh hệ thống (Âm lượng từng ứng dụng)"
        }
    }

    /// User-facing "why", shown by the onboarding card and the permission matrix.
    var explanation: String {
        switch self {
        case .accessibility:
            "Cho phép Monitor-Z nhận phím Play media toàn cục và tạm dừng Apple Music/iTunes khi chặn nhạc đang bật."
        case .appleEvents:
            "Cho phép Monitor-Z đọc các tab Safari/Google Chrome đang phát và đổi âm lượng từng tab. Nếu không có quyền này, âm lượng ứng dụng vẫn hoạt động nhưng âm lượng tab trình duyệt sẽ bị tắt."
        case .audioCapture:
            "Cho phép bộ trộn âm lượng từng ứng dụng ghi âm thanh đầu ra qua các tap tiến trình Core Audio. macOS liệt kê quyền này trong Ghi màn hình & âm thanh hệ thống; Monitor-Z không bao giờ đọc điểm ảnh màn hình hay đầu vào micro."
        }
    }

    /// Shown when the optional feature is unavailable because the permission is missing.
    var degradedExplanation: String {
        switch self {
        case .accessibility:
            "Phím media và chặn nhạc sẽ không khả dụng cho đến khi được cấp quyền Trợ năng."
        case .appleEvents:
            "Âm lượng tab trình duyệt bị tắt. Âm lượng ứng dụng và phần còn lại của Monitor-Z vẫn hoạt động."
        case .audioCapture:
            "Âm lượng từng ứng dụng không khả dụng. Tốc độ mạng, CPU/RAM/pin, âm lượng tab trình duyệt và chặn nhạc vẫn hoạt động."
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
            "Không rõ"
        case .notDetermined:
            "Chưa yêu cầu"
        case .granted:
            "Đã cấp"
        case .denied:
            "Chưa cấp"
        }
    }
}
