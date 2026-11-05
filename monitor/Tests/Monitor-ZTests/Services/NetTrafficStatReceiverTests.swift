import Foundation
import Testing

// MARK: - Helpers

private let UP_FLAGS = Int32(IFF_UP)
private let LOOPBACK_FLAGS = Int32(IFF_LOOPBACK | IFF_UP)

private func makeSnap(_ name: String, _ inB: UInt32, _ outB: UInt32, up: Bool = true) -> IfaceSnapshot {
    IfaceSnapshot(name: name, flags: up ? UP_FLAGS : 0, inBytes: inB, outBytes: outB)
}

/// A fake clock that starts at a fixed epoch and advances on demand.
final class FakeClock: @unchecked Sendable {
    private var _time: TimeInterval
    private let lock = NSLock()

    init(startingAt: TimeInterval = 1_000_000.0) {
        _time = startingAt
    }

    var current: Date {
        lock.withLock { Date(timeIntervalSinceReferenceDate: _time) }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock { _time += seconds }
    }

    var asClosure: @Sendable () -> Date {
        { [weak self] in self?.current ?? Date() }
    }
}

// MARK: - NetTrafficStatReceiver Tests

@Suite("NetTrafficStatReceiver Tests")
struct NetTrafficStatReceiverTests {
    // MARK: J2a: first sample -> 0 speed

    @Test("First sample always returns 0 speed (no previous baseline)")
    func firstSampleReturnsZero() async {
        let clock = FakeClock()
        let receiver = NetTrafficStatReceiver(
            scan: { [makeSnap("en0", 1000, 500)] },
            now: clock.asClosure
        )
        let result = await receiver.getSpeed(for: "en0")
        #expect(result?.download == 0.0)
        #expect(result?.upload == 0.0)
    }

    // MARK: J2a: second sample with exact elapsed time -> exact bytes/s

    @Test("Second sample after 1 s produces exact speed")
    func secondSampleExactSpeed() async {
        let clock = FakeClock()
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 0, 0)],
            [makeSnap("en0", 1000, 500)]
        ]
        let receiver = NetTrafficStatReceiver(
            scan: {
                let snap = snapshots[min(callIndex, snapshots.count - 1)]
                callIndex += 1
                return snap
            },
            now: clock.asClosure
        )

        // Seed baseline
        _ = await receiver.getSpeed(for: "en0")
        // Advance clock by exactly 1 s
        clock.advance(by: 1.0)
        let result = await receiver.getSpeed(for: "en0")
        // elapsed=1.0, divisor=max(1.0,0.1)=1.0 -> speed=1000/1.0=1000, 500/1.0=500
        #expect(result?.download == 1000.0)
        #expect(result?.upload == 500.0)
    }

    @Test("Second sample after 2 s produces exact speed with 2 s divisor")
    func secondSampleTwoSecondElapsed() async {
        let clock = FakeClock()
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 0, 0)],
            [makeSnap("en0", 2000, 400)]
        ]
        let receiver = NetTrafficStatReceiver(
            scan: {
                let snap = snapshots[min(callIndex, snapshots.count - 1)]
                callIndex += 1
                return snap
            },
            now: clock.asClosure
        )

        _ = await receiver.getSpeed(for: "en0")
        clock.advance(by: 2.0)
        let result = await receiver.getSpeed(for: "en0")
        // elapsed=2.0, divisor=2.0 -> download=1000, upload=200
        #expect(result?.download == 1000.0)
        #expect(result?.upload == 200.0)
    }

    // MARK: J2a: elapsed == 0 -> 0 (guard fires)

    @Test("Elapsed exactly 0 returns 0 speed (no division by zero)")
    func zeroDtReturnsZero() async {
        let clock = FakeClock()
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 0, 0)],
            [makeSnap("en0", 5000, 3000)]
        ]
        let receiver = NetTrafficStatReceiver(
            scan: {
                let snap = snapshots[min(callIndex, snapshots.count - 1)]
                callIndex += 1
                return snap
            },
            now: clock.asClosure
        )

        _ = await receiver.getSpeed(for: "en0")
        // Do NOT advance clock -> elapsed == 0
        let result = await receiver.getSpeed(for: "en0")
        #expect(result?.download == 0.0)
        #expect(result?.upload == 0.0)
    }

    // MARK: J2a: negative elapsed -> 0

    @Test("Negative elapsed (clock went backwards) returns 0 speed")
    func negativeDtReturnsZero() async {
        let clock = FakeClock(startingAt: 1_000_000.0)
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 0, 0)],
            [makeSnap("en0", 5000, 3000)]
        ]
        let receiver = NetTrafficStatReceiver(
            scan: {
                let snap = snapshots[min(callIndex, snapshots.count - 1)]
                callIndex += 1
                return snap
            },
            now: clock.asClosure
        )

        _ = await receiver.getSpeed(for: "en0")
        // Move clock backwards
        clock.advance(by: -5.0)
        let result = await receiver.getSpeed(for: "en0")
        #expect(result?.download == 0.0)
        #expect(result?.upload == 0.0)
    }

    // MARK: J2a: very small dt clamped to 0.1 s minimum

    @Test("Very small elapsed (0.05 s) is clamped to 0.1 s minimum divisor")
    func smallDtClampsToMinimum() async {
        let clock = FakeClock()
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 0, 0)],
            [makeSnap("en0", 1000, 500)]
        ]
        let receiver = NetTrafficStatReceiver(
            scan: {
                let snap = snapshots[min(callIndex, snapshots.count - 1)]
                callIndex += 1
                return snap
            },
            now: clock.asClosure
        )

        _ = await receiver.getSpeed(for: "en0")
        clock.advance(by: 0.05)
        let result = await receiver.getSpeed(for: "en0")
        // divisor = max(0.05, 0.1) = 0.1 -> download=10000, upload=5000
        #expect(result?.download == 10000.0)
        #expect(result?.upload == 5000.0)
    }

    // MARK: J2a: elapsed > 60 s -> 0

    @Test("Elapsed > 60 s resets speed to 0")
    func veryOldElapsedResetsSpeed() async {
        let clock = FakeClock()
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 0, 0)],
            [makeSnap("en0", 1000, 500)]
        ]
        let receiver = NetTrafficStatReceiver(
            scan: {
                let snap = snapshots[min(callIndex, snapshots.count - 1)]
                callIndex += 1
                return snap
            },
            now: clock.asClosure
        )

        _ = await receiver.getSpeed(for: "en0")
        clock.advance(by: 61.0)
        let result = await receiver.getSpeed(for: "en0")
        #expect(result?.download == 0.0)
        #expect(result?.upload == 0.0)
    }

    @Test("Elapsed exactly 60 s is NOT reset (boundary: > 60 resets)")
    func exactlySixtySecondsNotReset() async {
        let clock = FakeClock()
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 0, 0)],
            [makeSnap("en0", 600, 300)]
        ]
        let receiver = NetTrafficStatReceiver(
            scan: {
                let snap = snapshots[min(callIndex, snapshots.count - 1)]
                callIndex += 1
                return snap
            },
            now: clock.asClosure
        )

        _ = await receiver.getSpeed(for: "en0")
        clock.advance(by: 60.0)
        let result = await receiver.getSpeed(for: "en0")
        // elapsed=60.0, divisor=60.0 -> download=10, upload=5
        #expect(result?.download == 10.0)
        #expect(result?.upload == 5.0)
    }

    // MARK: J2a: UInt32 wrap-around paths — exact bytes/s

    @Test("UInt32 wrap-around for inBytes produces exact speed (path A: current < last)")
    func uint32WrapAroundInBytesExact() async {
        // last = UInt32.max - 10, current = 10
        // delta = Int64(10) + Int64(UInt32.max) + 1 - Int64(UInt32.max - 10) = 10 + 10 + 1 = 21
        let lastIn = UInt32.max - 10
        let currentIn: UInt32 = 10
        let expectedDeltaIn = Int(Int64(currentIn) + Int64(UInt32.max) + 1 - Int64(lastIn))
        #expect(expectedDeltaIn == 21)

        let clock = FakeClock()
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", lastIn, 0)],
            [makeSnap("en0", currentIn, 0)]
        ]
        let receiver = NetTrafficStatReceiver(
            scan: {
                let snap = snapshots[min(callIndex, snapshots.count - 1)]
                callIndex += 1
                return snap
            },
            now: clock.asClosure
        )

        _ = await receiver.getSpeed(for: "en0")
        clock.advance(by: 1.0)
        let result = await receiver.getSpeed(for: "en0")
        // elapsed=1.0, divisor=1.0 -> download = 21 / 1.0 = 21.0
        #expect(result?.download == 21.0)
        #expect(result?.upload == 0.0)
    }

    @Test("UInt32 wrap-around for outBytes produces exact speed (path B: current < last)")
    func uint32WrapAroundOutBytesExact() async {
        // last = UInt32.max - 5, current = 5
        // delta = Int64(5) + Int64(UInt32.max) + 1 - Int64(UInt32.max - 5) = 5 + 5 + 1 = 11
        let lastOut = UInt32.max - 5
        let currentOut: UInt32 = 5
        let expectedDeltaOut = Int(Int64(currentOut) + Int64(UInt32.max) + 1 - Int64(lastOut))
        #expect(expectedDeltaOut == 11)

        let clock = FakeClock()
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 0, lastOut)],
            [makeSnap("en0", 0, currentOut)]
        ]
        let receiver = NetTrafficStatReceiver(
            scan: {
                let snap = snapshots[min(callIndex, snapshots.count - 1)]
                callIndex += 1
                return snap
            },
            now: clock.asClosure
        )

        _ = await receiver.getSpeed(for: "en0")
        clock.advance(by: 1.0)
        let result = await receiver.getSpeed(for: "en0")
        // elapsed=1.0 -> upload = 11 / 1.0 = 11.0
        #expect(result?.download == 0.0)
        #expect(result?.upload == 11.0)
    }

    @Test("No wrap: current > last produces exact normal delta")
    func noWrapNormalDeltaExact() async {
        let clock = FakeClock()
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 100, 50)],
            [makeSnap("en0", 200, 150)]
        ]
        let receiver = NetTrafficStatReceiver(
            scan: {
                let snap = snapshots[min(callIndex, snapshots.count - 1)]
                callIndex += 1
                return snap
            },
            now: clock.asClosure
        )

        _ = await receiver.getSpeed(for: "en0")
        clock.advance(by: 1.0)
        let result = await receiver.getSpeed(for: "en0")
        // delta in=100, delta out=100, elapsed=1.0 -> both 100.0
        #expect(result?.download == 100.0)
        #expect(result?.upload == 100.0)
    }

    // MARK: - loopback skipped

    @Test("Loopback interface is skipped")
    func loopbackSkipped() async {
        let clock = FakeClock()
        let receiver = NetTrafficStatReceiver(
            scan: { [IfaceSnapshot(name: "lo0", flags: LOOPBACK_FLAGS, inBytes: 9999, outBytes: 9999)] },
            now: clock.asClosure
        )
        let result = await receiver.getSpeed(for: "lo0")
        #expect(result == nil)
    }

    // MARK: - unknown interface -> nil

    @Test("Unknown interface name returns nil")
    func unknownInterfaceReturnsNil() async {
        let clock = FakeClock()
        let receiver = NetTrafficStatReceiver(
            scan: { [makeSnap("en0", 100, 200)] },
            now: clock.asClosure
        )
        let result = await receiver.getSpeed(for: "en1")
        #expect(result == nil)
    }

    // MARK: - reset clears state

    @Test("reset() clears accumulated stats")
    func resetClearsStats() async {
        let clock = FakeClock()
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 0, 0)],
            [makeSnap("en0", 1000, 500)],
            [makeSnap("en0", 2000, 1000)]
        ]
        let receiver = NetTrafficStatReceiver(
            scan: {
                let snap = snapshots[min(callIndex, snapshots.count - 1)]
                callIndex += 1
                return snap
            },
            now: clock.asClosure
        )

        _ = await receiver.getSpeed(for: "en0") // seed (callIndex=1)
        clock.advance(by: 1.0)
        _ = await receiver.getSpeed(for: "en0") // second (callIndex=2)

        await receiver.reset()
        // After reset, next call seeds again (speed=0)
        clock.advance(by: 1.0)
        let afterReset = await receiver.getSpeed(for: "en0")
        #expect(afterReset?.download == 0.0)
        #expect(afterReset?.upload == 0.0)
    }

    // MARK: - disappeared interface pruned

    @Test("Disappeared interface is pruned from stats")
    func disappearedInterfacePruned() async {
        let clock = FakeClock()
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 100, 200)],
            []
        ]
        let receiver = NetTrafficStatReceiver(
            scan: {
                let snap = snapshots[min(callIndex, snapshots.count - 1)]
                callIndex += 1
                return snap
            },
            now: clock.asClosure
        )

        _ = await receiver.getSpeed(for: "en0") // seed (en0 present)
        clock.advance(by: 1.0)
        // On second scan en0 disappears; getSpeed for en0 should return nil
        let result = await receiver.getSpeed(for: "en0")
        #expect(result == nil)
    }
}
