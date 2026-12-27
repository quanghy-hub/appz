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

/// Namespace cho ánh xạ quyền thuần (extension chạm Speech framework nằm ở app target).
/// Trạng thái hiển thị từng quyền nằm ở cửa sổ quyền thống nhất (`PermissionManager`).
public enum DictationPermissionMapping {}
