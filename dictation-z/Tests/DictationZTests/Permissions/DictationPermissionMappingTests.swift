import Speech
import Testing

/// Ánh xạ thuần trạng thái quyền -> trạng thái Settings: không prompt, không I/O.
@Suite("DictationPermissionMapping")
struct DictationPermissionMappingTests {
    @Test("Speech authorization status ánh xạ đúng ba trạng thái hiển thị")
    func mapsSpeechStatus() {
        #expect(DictationPermissionMapping.speechAccess(for: .authorized) == .authorized)
        #expect(DictationPermissionMapping.speechAccess(for: .denied) == .denied)
        #expect(DictationPermissionMapping.speechAccess(for: .restricted) == .denied)
        #expect(DictationPermissionMapping.speechAccess(for: .notDetermined) == .notDetermined)
        #expect(DictationPermissionMapping.speechState(.authorized) == .granted)
        #expect(DictationPermissionMapping.speechState(.denied) == .denied)
        #expect(DictationPermissionMapping.speechState(.notDetermined) == .notDetermined)
    }

    @Test("Microphone và Accessibility ánh xạ sang trạng thái Settings như UI trước đây")
    func mapsMicrophoneAndAccessibility() {
        #expect(DictationPermissionMapping.microphoneState(.granted) == .granted)
        #expect(DictationPermissionMapping.microphoneState(.denied) == .denied)
        #expect(DictationPermissionMapping.microphoneState(.undetermined) == .notDetermined)
        #expect(DictationPermissionMapping.accessibilityState(granted: true) == .granted)
        #expect(DictationPermissionMapping.accessibilityState(granted: false) == .denied)
    }
}
