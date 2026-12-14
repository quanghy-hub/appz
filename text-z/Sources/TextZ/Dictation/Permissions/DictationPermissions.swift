import AppKit
import AppzPermissions
import Foundation
import Speech

/// Phần chạm Speech framework của `DictationPermissionMapping` (core giữ mapping thuần):
/// đọc trạng thái hiện tại và xin quyền hệ thống đều ở lại app target.
extension DictationPermissionMapping {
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
        title: L10n.string("dictation.permissionPrompt.accessibilityTitle"),
        description: L10n.string("dictation.permissionPrompt.accessibilityDescription"),
        iconSystemName: "hand.raised.fill",
        isRequired: true
    )

    let coordinator: PermissionCoordinator

    init(coordinator: PermissionCoordinator? = nil) {
        self.coordinator = coordinator ?? PermissionCoordinator(
            appIdentity: AppIdentity(
                name: "Dictation",
                subtitle: L10n.string("dictation.permissionPrompt.subtitle"),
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
