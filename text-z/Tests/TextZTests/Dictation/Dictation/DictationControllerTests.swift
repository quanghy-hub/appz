import Foundation
import Testing

/// Fake recorder: không chạm micro thật, test tự đẩy mẫu âm vào bằng `emit`.
private final class FakeRecorder: AudioRecording {
    var onSamples: (@Sendable ([Float]) -> Void)?
    private(set) var startCount = 0
    private(set) var stopCount = 0

    func start() throws {
        startCount += 1
    }

    func stop() {
        stopCount += 1
    }

    func emit(_ samples: [Float]) {
        onSamples?(samples)
    }
}

@MainActor
private final class FakeOverlay: OverlayControlling {
    struct Result: Equatable {
        var text: String
        var engine: String
        var pasted: Bool
        var needsAccessibility: Bool
    }

    private(set) var listeningEngines: [String?] = []
    private(set) var updates: [String] = []
    private(set) var processingCount = 0
    private(set) var results: [Result] = []
    private(set) var errors: [String] = []
    private(set) var hiddenCount = 0
    private(set) var suspendForPasteCount = 0
    var currentText = ""

    func suspendForPaste() {
        suspendForPasteCount += 1
    }

    func showListening(engine: String?) {
        listeningEngines.append(engine)
    }

    func update(text: String) {
        updates.append(text)
    }

    func showProcessing() {
        processingCount += 1
    }

    func showResult(
        _ text: String,
        engine: String,
        pasted: Bool,
        latencyMilliseconds _: Int?,
        needsAccessibility: Bool
    ) {
        results.append(Result(text: text, engine: engine, pasted: pasted, needsAccessibility: needsAccessibility))
    }

    func showError(_ message: String) {
        errors.append(message)
    }

    func hide() {
        hiddenCount += 1
    }
}

@MainActor
private final class FakeTextInserter: TextInserting {
    var outcome: TextInserter.Outcome = .pasted
    private(set) var inserted: [String] = []

    func insert(_ text: String) async -> TextInserter.Outcome {
        inserted.append(text)
        return outcome
    }
}

@MainActor
private final class ControllerFakeEngine: TranscriptionEngine {
    let kind: EngineKind
    var onPartial: ((String) -> Void)?
    var failEnd = false
    var text = "hello world"
    private(set) var appended: [Float] = []

    init(kind: EngineKind) {
        self.kind = kind
    }

    func begin(vocabulary _: [String]) async throws {}

    func append(_ samples: [Float]) async {
        appended.append(contentsOf: samples)
    }

    func end() async throws -> String {
        if failEnd {
            throw DictationError.http(status: 500, message: "boom")
        }
        return text
    }

    func cancel() async {}
}

/// Controller/session với toàn fake: không audio, mạng, clipboard hay UI thật.
@Suite("DictationController")
@MainActor
struct DictationControllerTests {
    private func makePreferences(order: [EngineKind]) -> DictationPreferences {
        let suite = "TextZTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let preferences = DictationPreferences(defaults: defaults)
        preferences.engineOrder = order
        preferences.vocabulary = []
        preferences.replacements = [:]
        return preferences
    }

    private func makeController(
        preferences: DictationPreferences,
        engines: [EngineKind: ControllerFakeEngine],
        recorder: FakeRecorder,
        overlay: FakeOverlay,
        inserter: FakeTextInserter,
        microphoneAuthorization: @escaping () -> MicrophoneAuthorization = { .granted },
        requestMicrophonePermission: @escaping () async -> Bool = { true },
        openMicrophoneSettings: @escaping () -> Void = {}
    ) -> DictationController {
        DictationController(
            preferences: preferences,
            recorder: recorder,
            overlay: overlay,
            textInserter: inserter,
            engineFactory: { engines[$0] },
            // Không đọc Keychain thật trong test: bundle test không ký nên có thể treo ở prompt hệ thống.
            hasKey: { _ in true },
            microphoneAuthorization: microphoneAuthorization,
            requestMicrophonePermission: requestMicrophonePermission,
            openMicrophoneSettings: openMicrophoneSettings
        )
    }

    /// Chờ điều kiện đúng trong tối đa ~2 giây thay vì ngủ một giấc cố định.
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0 ..< 100 where !condition() {
            try? await Task.sleep(for: .milliseconds(20)) // sub-allow: poll interval inside waitUntil(condition:) above, not a fixed wait
        }
    }

    private func loudSecond() -> [Float] {
        [Float](repeating: 0.2, count: AudioPCM.sampleRate)
    }

    @Test("Thu xong và dán thành công thì chèn transcript qua text inserter và tự ẩn overlay")
    func insertsTranscriptAfterRecording() async {
        let apple = ControllerFakeEngine(kind: .apple)
        let recorder = FakeRecorder()
        let overlay = FakeOverlay()
        let inserter = FakeTextInserter()
        let controller = makeController(
            preferences: makePreferences(order: [.apple, .gemini, .groq]),
            engines: [.apple: apple],
            recorder: recorder,
            overlay: overlay,
            inserter: inserter
        )

        controller.begin()
        #expect(controller.state == .recording)
        await waitUntil { !overlay.listeningEngines.isEmpty }
        recorder.emit(loudSecond())
        await waitUntil { !apple.appended.isEmpty }
        controller.end()
        await waitUntil { controller.state == .idle }

        #expect(controller.state == .idle)
        // TranscriptPolisher chuẩn hoá hoa đầu câu + dấu chấm cuối câu như hành vi thật.
        #expect(inserter.inserted == ["Hello world."])
        #expect(overlay.suspendForPasteCount == 1)
        #expect(overlay.results.isEmpty)
        #expect(overlay.hiddenCount == 1)
        #expect(overlay.errors.isEmpty)
    }

    @Test("Dán không thành công (copiedOnly/unconfirmed) thì giữ lại overlay để copy tay")
    func keepsOverlayWhenPasteNotConfirmed() async {
        let apple = ControllerFakeEngine(kind: .apple)
        let recorder = FakeRecorder()
        let overlay = FakeOverlay()
        let inserter = FakeTextInserter()
        inserter.outcome = .unconfirmed
        let controller = makeController(
            preferences: makePreferences(order: [.apple]),
            engines: [.apple: apple],
            recorder: recorder,
            overlay: overlay,
            inserter: inserter
        )

        controller.begin()
        await waitUntil { !overlay.listeningEngines.isEmpty }
        recorder.emit(loudSecond())
        await waitUntil { !apple.appended.isEmpty }
        controller.end()
        await waitUntil { controller.state == .idle }

        #expect(controller.state == .idle)
        #expect(overlay.hiddenCount == 0)
        #expect(overlay.results.first?.engine == EngineKind.apple.displayName)
        #expect(overlay.results.first?.pasted == false)
        #expect(overlay.errors.isEmpty)
    }

    @Test("Engine đầu lỗi ở bước chốt thì chạy lại audio bằng engine kế và chèn kết quả đó")
    func fallsBackToNextEngineAndInsertsItsResult() async {
        let apple = ControllerFakeEngine(kind: .apple)
        apple.failEnd = true
        let groq = ControllerFakeEngine(kind: .groq)
        let recorder = FakeRecorder()
        let overlay = FakeOverlay()
        let inserter = FakeTextInserter()
        let controller = makeController(
            preferences: makePreferences(order: [.apple, .groq, .gemini]),
            engines: [.apple: apple, .groq: groq],
            recorder: recorder,
            overlay: overlay,
            inserter: inserter
        )

        controller.begin()
        await waitUntil { !overlay.listeningEngines.isEmpty }
        recorder.emit(loudSecond())
        await waitUntil { !apple.appended.isEmpty }
        controller.end()
        await waitUntil { controller.state == .idle }

        #expect(controller.state == .idle)
        #expect(groq.appended.count == AudioPCM.sampleRate)
        #expect(inserter.inserted == ["Hello world."])
        #expect(overlay.suspendForPasteCount == 1)
        #expect(overlay.results.isEmpty)
        #expect(overlay.hiddenCount == 1)
        #expect(overlay.errors.isEmpty)
    }

    @Test("Micro chưa cấp quyền thì báo lỗi, mở System Settings và không khởi động recorder")
    func micUndeterminedShowsErrorAndOpensSettings() async {
        let recorder = FakeRecorder()
        let overlay = FakeOverlay()
        let inserter = FakeTextInserter()
        var openedSettings = false
        let controller = makeController(
            preferences: makePreferences(order: [.apple]),
            engines: [.apple: ControllerFakeEngine(kind: .apple)],
            recorder: recorder,
            overlay: overlay,
            inserter: inserter,
            microphoneAuthorization: { .undetermined },
            requestMicrophonePermission: { false },
            openMicrophoneSettings: { openedSettings = true }
        )

        controller.begin()
        await waitUntil { controller.state == .idle }

        #expect(controller.state == .idle)
        #expect(recorder.startCount == 0)
        #expect(openedSettings)
        #expect(overlay.errors.first?.contains(L10n.string("dictation.controller.microphoneNotGranted")) == true)
        #expect(inserter.inserted.isEmpty)
    }

    @Test("Transcript trống sau khi làm sạch thì báo lỗi thay vì chèn chuỗi rỗng")
    func emptyTranscriptShowsErrorAndInsertsNothing() async {
        let apple = ControllerFakeEngine(kind: .apple)
        apple.text = "   "
        let recorder = FakeRecorder()
        let overlay = FakeOverlay()
        let inserter = FakeTextInserter()
        let controller = makeController(
            preferences: makePreferences(order: [.apple]),
            engines: [.apple: apple],
            recorder: recorder,
            overlay: overlay,
            inserter: inserter
        )

        controller.begin()
        await waitUntil { !overlay.listeningEngines.isEmpty }
        recorder.emit(loudSecond())
        await waitUntil { !apple.appended.isEmpty }
        controller.end()
        await waitUntil { controller.state == .idle }

        #expect(controller.state == .idle)
        #expect(inserter.inserted.isEmpty)
        #expect(overlay.results.isEmpty)
        #expect(overlay.errors == [L10n.string("dictation.controller.emptyResult")])
    }

    @Test("Huỷ giữa lúc thu thì dừng recorder, ẩn overlay và về idle")
    func cancelStopsRecording() async {
        let recorder = FakeRecorder()
        let overlay = FakeOverlay()
        let inserter = FakeTextInserter()
        let controller = makeController(
            preferences: makePreferences(order: [.apple]),
            engines: [.apple: ControllerFakeEngine(kind: .apple)],
            recorder: recorder,
            overlay: overlay,
            inserter: inserter
        )

        controller.begin()
        await waitUntil { !overlay.listeningEngines.isEmpty }
        controller.cancel()

        #expect(controller.state == .idle)
        #expect(recorder.stopCount >= 1)
        #expect(overlay.hiddenCount == 1)
        #expect(inserter.inserted.isEmpty)
    }

    @Test("Nút Paste trên popup kết quả dán lại và tự ẩn khi thành công")
    func retryPasteHidesOverlayOnSuccess() async {
        let recorder = FakeRecorder()
        let overlay = FakeOverlay()
        let inserter = FakeTextInserter()
        overlay.currentText = "Không có phần deploy luôn."
        let controller = makeController(
            preferences: makePreferences(order: [.apple]),
            engines: [.apple: ControllerFakeEngine(kind: .apple)],
            recorder: recorder,
            overlay: overlay,
            inserter: inserter
        )

        controller.retryPaste()
        await waitUntil { overlay.hiddenCount == 1 }

        #expect(overlay.suspendForPasteCount == 1)
        #expect(inserter.inserted == ["Không có phần deploy luôn."])
        #expect(overlay.hiddenCount == 1)
    }
}
