import Foundation
import Testing

@MainActor
private final class FakeEngine: TranscriptionEngine {
    let kind: EngineKind
    var onPartial: ((String) -> Void)?
    var failBegin = false
    var failEnd = false
    var appended: [Float] = []
    var text = "xin chào"

    init(kind: EngineKind) {
        self.kind = kind
    }

    func begin(vocabulary _: [String]) async throws {
        if failBegin {
            throw DictationError.http(status: 429, message: "rate limit")
        }
    }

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

@Suite("DictationSession")
@MainActor
struct DictationSessionTests {
    @Test("Tự nhảy sang engine kế khi engine đầu không mở được")
    func skipsFailingEngine() async throws {
        let engines: [EngineKind: FakeEngine] = [
            .gemini: FakeEngine(kind: .gemini),
            .groq: FakeEngine(kind: .groq)
        ]
        engines[.gemini]?.failBegin = true

        let session = DictationSession(
            candidates: [.gemini, .groq],
            minDuration: 0,
            factory: { engines[$0] }
        )
        let kind = try await session.start(vocabulary: [])
        await session.append([Float](repeating: 0.2, count: 1600))
        let result = try await session.finish()

        #expect(kind == .groq)
        #expect(result.engine == .groq)
        #expect(result.text == "xin chào")
    }

    @Test("Engine cuối lỗi thì chạy lại toàn bộ audio bằng engine sau")
    func retriesWithBufferedAudio() async throws {
        let first = FakeEngine(kind: .gemini)
        first.failEnd = true
        let second = FakeEngine(kind: .groq)
        let engines: [EngineKind: FakeEngine] = [.gemini: first, .groq: second]

        let session = DictationSession(
            candidates: [.gemini, .groq],
            minDuration: 0,
            factory: { engines[$0] }
        )
        _ = try await session.start(vocabulary: ["commit"])
        await session.append([Float](repeating: 0.2, count: 1600))
        let result = try await session.finish()

        #expect(result.engine == .groq)
        #expect(second.appended.count == 1600)
    }

    @Test("Audio quá nhỏ bị coi là im lặng")
    func rejectsSilence() async throws {
        let engine = FakeEngine(kind: .apple)
        let session = DictationSession(
            candidates: [.apple],
            minDuration: 0,
            factory: { _ in engine }
        )
        _ = try await session.start(vocabulary: [])
        await session.append([Float](repeating: 0, count: 1600))

        await #expect(throws: DictationError.emptyAudio) {
            try await session.finish()
        }
    }
}
