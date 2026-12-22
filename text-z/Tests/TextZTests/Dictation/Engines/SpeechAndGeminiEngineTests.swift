import Foundation
import Testing

@Suite("AppleSpeechEngine & GeminiLiveEngine")
@MainActor
struct SpeechAndGeminiEngineTests {
    @Test("resolveDefaultLocale prefers Vietnamese when present in preferredLanguages")
    func appleLocalePrefersVietnamese() {
        #expect(AppleSpeechEngine.resolveDefaultLocale(preferredLanguages: ["en-US", "vi-VN"]).identifier == "vi-VN")
        #expect(AppleSpeechEngine.resolveDefaultLocale(preferredLanguages: ["en-US", "ja-JP"]).identifier == "en-US")
        #expect(AppleSpeechEngine.resolveDefaultLocale(preferredLanguages: []).identifier == "vi_VN")
    }

    @Test("GeminiLiveEngine.handleReceiveError wakes waiters immediately and skips stale generation")
    func geminiReceiveErrorSetsFailureAndSkipsStale() async {
        let engine = GeminiLiveEngine(apiKey: "test", model: "gemini-3.5-transcribe-live")
        // Stale generation must not fail the session or throw.
        engine.handleReceiveError(URLError(.cannotConnectToHost), generation: 99)
        // Current generation wakes turn completion cleanly and throws the transport failure on end().
        engine.handleReceiveError(URLError(.cannotConnectToHost), generation: 0)
        do {
            _ = try await engine.end()
            Issue.record("Expected transport failure from GeminiLiveEngine.end()")
        } catch let DictationError.http(status, _) {
            #expect(status == 0)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
