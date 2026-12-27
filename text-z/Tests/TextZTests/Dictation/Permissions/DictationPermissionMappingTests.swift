import Speech
import Testing

/// Ánh xạ thuần trạng thái Speech -> `SpeechAccess`: không prompt, không I/O.
@Suite("DictationPermissionMapping")
struct DictationPermissionMappingTests {
    @Test("Speech authorization status ánh xạ đúng")
    func mapsSpeechStatus() {
        #expect(DictationPermissionMapping.speechAccess(for: .authorized) == .authorized)
        #expect(DictationPermissionMapping.speechAccess(for: .denied) == .denied)
        #expect(DictationPermissionMapping.speechAccess(for: .restricted) == .denied)
        #expect(DictationPermissionMapping.speechAccess(for: .notDetermined) == .notDetermined)
    }
}
