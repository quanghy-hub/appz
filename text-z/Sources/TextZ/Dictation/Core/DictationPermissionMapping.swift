import Foundation

/// Trạng thái quyền Speech Recognition, dùng cho UI.
public enum SpeechAccess: Equatable {
    case authorized
    case denied
    case notDetermined
}

/// Trạng thái quyền Microphone (enum thuần; việc đọc trạng thái hệ thống nằm ở app).
public enum MicrophoneAuthorization {
    case granted
    case denied
    case undetermined
}

/// Trạng thái hiển thị của một quyền trong Settings.
public enum SettingsPermissionState: Equatable {
    case granted
    case notDetermined
    case denied

    public var label: String {
        switch self {
        case .granted: L10n.string("dictation.permissionState.granted")
        case .notDetermined: L10n.string("dictation.permissionState.notDetermined")
        case .denied: L10n.string("dictation.permissionState.denied")
        }
    }
}

/// Ánh xạ thuần từ trạng thái hệ thống sang trạng thái hiển thị trong Settings.
/// Tách khỏi I/O để test được mà không cần phần cứng hay prompt hệ thống.
/// Các hàm chạm Speech/AVFoundation (đọc trạng thái hiện tại, xin quyền) ở lại app target.
public enum DictationPermissionMapping {
    /// Accessibility là quyền nhị phân: chưa cấp thì coi như bị chặn.
    public static func accessibilityState(granted: Bool) -> SettingsPermissionState {
        granted ? .granted : .denied
    }

    public static func microphoneState(_ access: MicrophoneAuthorization) -> SettingsPermissionState {
        switch access {
        case .granted: .granted
        case .denied: .denied
        case .undetermined: .notDetermined
        }
    }

    public static func speechState(_ access: SpeechAccess) -> SettingsPermissionState {
        switch access {
        case .authorized: .granted
        case .denied: .denied
        case .notDetermined: .notDetermined
        }
    }
}
