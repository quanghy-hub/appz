import Foundation

/// Nguồn audio cho controller: bản thật là `AudioRecorder`, test dùng fake không chạm micro.
protocol AudioRecording: AnyObject {
    var onSamples: (@Sendable ([Float]) -> Void)? { get set }
    func start() throws
    func stop()
}

extension AudioRecorder: AudioRecording {}

/// Overlay HUD: protocol để controller test được mà không tạo panel/UI thật.
@MainActor
protocol OverlayControlling: AnyObject {
    func showListening(engine: String?)
    func update(text: String)
    func showProcessing()
    func showResult(
        _ text: String,
        engine: String,
        pasted: Bool,
        latencyMilliseconds: Int?,
        needsAccessibility: Bool
    )
    func showError(_ message: String)
    func hide()
}

extension OverlayController: OverlayControlling {}

/// Chèn transcript: protocol để test controller không đụng clipboard hay gửi ⌘V thật.
@MainActor
protocol TextInserting {
    func insert(_ text: String) async -> TextInserter.Outcome
}

/// Bản production: dùng `TextInserter` tĩnh như trước.
@MainActor
struct LiveTextInserter: TextInserting {
    func insert(_ text: String) async -> TextInserter.Outcome {
        await TextInserter.insert(text)
    }
}

/// Tạo engine từ key đã lưu trong Keychain; tách khỏi controller để AppDelegate
/// tiêm vào như một factory closure. `@MainActor` vì các engine thật đều isolated
/// theo MainActor như `DictationSession` gọi factory.
@MainActor
enum DefaultEngineFactory {
    static func makeEngine(_ kind: EngineKind, geminiModel: String) -> TranscriptionEngine? {
        switch kind {
        case .gemini:
            guard let key = KeychainStore.read(KeychainStore.account(for: .gemini)), !key.isEmpty else { return nil }
            return GeminiLiveEngine(apiKey: key, model: geminiModel)
        case .groq:
            guard let key = KeychainStore.read(KeychainStore.account(for: .groq)), !key.isEmpty else { return nil }
            return GroqEngine(apiKey: key)
        case .apple:
            return AppleSpeechEngine()
        }
    }
}
