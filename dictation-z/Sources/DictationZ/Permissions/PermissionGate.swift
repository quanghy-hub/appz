import AppKit
import AppzHotKey
import Foundation
import Speech

/// Cổng xin quyền hệ thống. Mọi lần bị từ chối đều được log để engine không tắt trong im lặng.
@MainActor
final class PermissionGate {
    /// Trạng thái quyền Speech Recognition, dùng cho UI.
    enum SpeechAccess: Equatable {
        case authorized
        case denied
        case notDetermined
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

    /// Trạng thái hiện tại, không await — dùng để vẽ UI và kiểm tra trước khi thu.
    static func speechAccess() -> SpeechAccess {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: .authorized
        case .denied, .restricted: .denied
        case .notDetermined: .notDetermined
        @unknown default: .denied
        }
    }

    /// `true` khi user đã từ chối (hoặc hệ thống chặn) Speech Recognition.
    static func speechDenied() -> Bool {
        speechAccess() == .denied
    }

    func requestAccessibility() {
        if !AXIsProcessTrusted() {
            AppzShortcutMonitor.promptAccessibility()
        }
    }

    func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility", name: "accessibility")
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
