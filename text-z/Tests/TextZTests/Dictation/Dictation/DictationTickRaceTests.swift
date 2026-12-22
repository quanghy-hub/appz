import Foundation
import Testing

private final class TickTestRecorder: AudioRecording {
    var onSamples: (@Sendable ([Float]) -> Void)?
    func start() throws {}
    func stop() {}
}

@MainActor
private final class TickTestOverlay: OverlayControlling {
    var currentText: String = "đoạn đang nói"
    var tickBaselineActive = false
    private(set) var resetCount = 0
    private(set) var invalidatedCount = 0

    func resetAfterTickInsert() {
        resetCount += 1
        tickBaselineActive = true
        currentText = ""
    }

    func invalidateTickBaseline() {
        invalidatedCount += 1
        tickBaselineActive = false
    }

    func showListening(engine _: String?) {}
    func update(text _: String) {}
    func showProcessing() {}
    func showResult(_: String, engine _: String, pasted _: Bool, latencyMilliseconds _: Int?, needsAccessibility _: Bool) {}
    func showError(_: String) {}
    func hide() {}
}

@MainActor
private final class SlowTickInserter: TextInserting {
    var outcome: TextInserter.Outcome = .pasted
    func insert(_: String) async -> TextInserter.Outcome {
        try? await Task.sleep(for: .milliseconds(200))
        return outcome
    }
}

@MainActor
private final class TickTestEngine: TranscriptionEngine {
    let kind: EngineKind = .apple
    var onPartial: ((String) -> Void)?
    func begin(vocabulary _: [String]) async throws {}
    func append(_: [Float]) async {}
    func end() async throws -> String { "đoạn đang nói" }
    func cancel() async {}
}

@Suite("DictationController tick race")
@MainActor
struct DictationTickRaceTests {
    @Test("invalidateTickTask clears tickBaseline when a tick paste is still in flight")
    func invalidateTickClearsInFlightBaseline() throws {
        let suite = "TextZTickRace-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let preferences = DictationPreferences(defaults: defaults)
        preferences.engineOrder = [.apple]
        let overlay = TickTestOverlay()
        let controller = DictationController(
            preferences: preferences,
            recorder: TickTestRecorder(),
            overlay: overlay,
            textInserter: SlowTickInserter(),
            engineFactory: { _ in TickTestEngine() },
            hasKey: { _ in true },
            microphoneAuthorization: { .granted },
            requestMicrophonePermission: { true },
            openMicrophoneSettings: {}
        )
        controller.state = .recording
        controller.commitCurrentText()
        #expect(overlay.resetCount == 1)
        #expect(overlay.tickBaselineActive)
        #expect(controller.tickPasteInFlight)

        controller.invalidateTickTask()
        #expect(!controller.tickPasteInFlight)
        #expect(overlay.invalidatedCount == 1)
        #expect(!overlay.tickBaselineActive)
    }
}
