import Foundation
import Testing

/// Concurrency contract for the lock-protected state shared between the real-time IOProc callback and
/// the main thread. TaskGroup only: no fixed sleeps, no real CoreAudio device needed.
@Suite("ProcessGainRenderer concurrency")
struct ProcessGainRendererConcurrencyTests {
    @Test("GainState survives 200 parallel writers and readers without losing an update", .timeLimit(.minutes(1)))
    func gainStateStress() async {
        let state = ProcessGainRenderer.GainState(value: 0)
        let expected = Set((0 ..< 200).map { Float($0) })

        await withTaskGroup(of: Void.self) { group in
            for index in 0 ..< 200 {
                group.addTask {
                    state.value = Float(index)
                    _ = state.value
                }
            }
        }

        // A single writer always wins the last write; the point is that no tearing/lost store happens and
        // every reader sees one of the written values.
        #expect(expected.contains(state.value), "The gain must always hold one of the written values")

        // Sequential check afterwards: the lock exposes every store to the next reader.
        for index in 0 ..< 200 {
            state.value = Float(index)
            #expect(state.value == Float(index))
        }
    }

    @Test("Concurrent readers never observe a torn value while writers publish", .timeLimit(.minutes(1)))
    func gainStateReadersSeePublishedValues() async {
        let state = ProcessGainRenderer.GainState(value: 1)
        let sentinels: Set<Float> = [0, 0.5, 1, 1.5, 2]

        await withTaskGroup(of: Bool.self) { group in
            for _ in 0 ..< 100 {
                group.addTask {
                    for sentinel in sentinels {
                        state.value = sentinel
                        _ = state.value
                    }
                    return sentinels.contains(state.value)
                }
            }
            for await isKnownValue in group {
                #expect(isKnownValue, "Every observed gain must be a value a writer published")
            }
        }
        #expect(sentinels.contains(state.value))
    }

    @Test("StopGuard has exactly one winner across 200 parallel stop() calls", .timeLimit(.minutes(1)))
    func stopGuardSingleWinner() async {
        let guardState = ProcessGainRenderer.StopGuard()
        let winners = await withTaskGroup(of: Bool.self) { group in
            for _ in 0 ..< 200 {
                group.addTask { guardState.markStopped() }
            }
            var count = 0
            for await won in group where won {
                count += 1
            }
            return count
        }

        #expect(winners == 1, "Exactly one caller may perform the teardown")
        #expect(!guardState.markStopped(), "A stop() after the winner must be a no-op")
    }
}
