import AppKit
import AppzPermissions
import Foundation
import Speech

/// Trạng thái quyền Speech Recognition, dùng cho UI.
enum SpeechAccess: Equatable {
    case authorized
    case denied
    case notDetermined
}

/// Ánh xạ thuần từ trạng thái hệ thống sang trạng thái hiển thị trong Settings.
/// Tách khỏi I/O để test được mà không cần phần cứng hay prompt hệ thống.
enum DictationPermissionMapping {
    /// Trạng thái Speech Recognition -> trạng thái trong Settings.
    static func speechAccess(for status: SFSpeechRecognizerAuthorizationStatus) -> SpeechAccess {
        switch status {
        case .authorized: .authorized
        case .denied, .restricted: .denied
        case .notDetermined: .notDetermined
        @unknown default: .denied
        }
    }

    /// Trạng thái hiện tại, không await — dùng để vẽ UI và kiểm tra trước khi thu.
    static func speechAccess() -> SpeechAccess {
        speechAccess(for: SFSpeechRecognizer.authorizationStatus())
    }

    /// `true` khi user đã từ chối (hoặc hệ thống chặn) Speech Recognition.
    static func speechDenied() -> Bool {
        speechAccess() == .denied
    }

    /// Không chờ vô hạn: macOS đôi khi không hiện prompt (app menu bar, chưa active).
    /// Sau 2 giây vẫn chưa trả lời thì coi như chưa cấp và để UI mở System Settings.
    static func requestSpeechPermission() async -> Bool {
        switch speechAccess() {
        case .authorized:
            return true
        case .denied:
            DebugLog.write("speech auth denied status=\(SFSpeechRecognizer.authorizationStatus().rawValue)")
            return false
        case .notDetermined:
            let granted = await withCheckedContinuation { continuation in
                let wait = PermissionWait(continuation)
                SFSpeechRecognizer.requestAuthorization { status in
                    DebugLog.write("speech auth callback status=\(status.rawValue)")
                    wait.resolve(status == .authorized)
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                    wait.resolve(false)
                }
            }
            if !granted {
                DebugLog.write("speech auth not granted status=\(SFSpeechRecognizer.authorizationStatus().rawValue)")
            }
            return granted
        }
    }

    /// Accessibility là quyền nhị phân: chưa cấp thì coi như bị chặn.
    static func accessibilityState(granted: Bool) -> SettingsPermissionState {
        granted ? .granted : .denied
    }

    static func microphoneState(_ access: AudioRecorder.MicrophoneAuthorization) -> SettingsPermissionState {
        switch access {
        case .granted: .granted
        case .denied: .denied
        case .undetermined: .notDetermined
        }
    }

    static func speechState(_ access: SpeechAccess) -> SettingsPermissionState {
        switch access {
        case .authorized: .granted
        case .denied: .denied
        case .notDetermined: .notDetermined
        }
    }

    /// Guard resume-once: callback của hệ thống và timer có thể cùng tới (hoặc không bao giờ tới).
    private final class PermissionWait: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Bool, Never>?

        init(_ continuation: CheckedContinuation<Bool, Never>) {
            self.continuation = continuation
        }

        func resolve(_ granted: Bool) {
            lock.lock()
            let pending = continuation
            continuation = nil
            lock.unlock()
            pending?.resume(returning: granted)
        }
    }
}

/// Cổng quyền dùng chung qua `PermissionCoordinator` (AppzPermissions) cho Accessibility.
/// Microphone và Speech Recognition chưa có `MacPermissionType` dùng chung nên vẫn xin/
/// mở System Settings trực tiếp như trước; phần Accessibility đi qua coordinator để
/// trạng thái, prompt và vòng theo dõi dùng một mối duy nhất.
@MainActor
final class DictationPermissions {
    static let shared = DictationPermissions()

    static let accessibilityItem = PermissionItem(
        id: "accessibility",
        type: .accessibility,
        title: "Quyền Accessibility",
        description: "Bắt buộc để Dictation-Z bắt phím tắt toàn hệ thống và dán ⌘V.",
        iconSystemName: "hand.raised.fill",
        isRequired: true
    )

    let coordinator: PermissionCoordinator

    init(coordinator: PermissionCoordinator? = nil) {
        self.coordinator = coordinator ?? PermissionCoordinator(
            appIdentity: AppIdentity(
                name: "Dictation-Z",
                subtitle: "Để nhận phím tắt toàn hệ thống và tự dán văn bản, vui lòng cấp cho Dictation-Z các quyền dưới đây.",
                iconSystemName: "mic.fill"
            ),
            items: [Self.accessibilityItem]
        )
    }

    /// Đọc trực tiếp qua coordinator (live checker), không dùng cache đã publish
    /// để quyết định dán hồi hay chỉ copy tại thời điểm chèn.
    var accessibilityGranted: Bool {
        coordinator.isGranted(for: .accessibility)
    }

    /// Đồng bộ cache đã publish của coordinator với hệ thống (nút "Kiểm tra lại", lúc app active).
    func refresh() {
        coordinator.checkPermissions()
    }

    func requestAccessibility() {
        guard !accessibilityGranted else { return }
        coordinator.requestPermission(for: Self.accessibilityItem)
    }

    func openAccessibilitySettings() {
        coordinator.openSettings(for: Self.accessibilityItem)
    }

    func openMicrophoneSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone", name: "microphone")
    }

    func openSpeechSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition", name: "speech")
    }

    /// URL System Settings hỏng thì phải thấy trong log, không im lặng.
    private func open(_ string: String, name: String) {
        guard let url = URL(string: string) else {
            DebugLog.write("settings URL invalid pane=\(name)")
            return
        }
        if !NSWorkspace.shared.open(url) {
            DebugLog.write("settings open failed pane=\(name)")
        }
    }
}
