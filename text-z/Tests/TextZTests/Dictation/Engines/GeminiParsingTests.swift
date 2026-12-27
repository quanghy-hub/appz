import Foundation
import Testing

@Suite("Gemini frame parsing")
struct GeminiParsingTests {
    @Test("Đọc final và interim transcription")
    func readsTranscriptionNodes() {
        let finalFrame: [String: Any] = [
            "serverContent": [
                "inputTranscription": ["text": "anh review cái commit"]
            ]
        ]
        #expect(GeminiFrameParsing.findTranscriptionText(named: "inputTranscription", in: finalFrame)
            == "anh review cái commit")

        let interimFrame: [String: Any] = [
            "serverContent": [
                "interimInputTranscription": ["text": "anh review"]
            ]
        ]
        #expect(GeminiFrameParsing.findTranscriptionText(named: "interimInputTranscription", in: interimFrame)
            == "anh review")
        #expect(GeminiFrameParsing.findTranscriptionText(named: "inputTranscription", in: interimFrame) == nil)
    }

    @Test("Nhận ra setupComplete là object rỗng")
    func recognisesEmptySetupComplete() {
        let frame: [String: Any] = ["setupComplete": [String: Any]()]
        #expect(GeminiFrameParsing.findValue(forKey: "setupComplete", in: frame) != nil)
    }
}
