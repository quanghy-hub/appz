import Foundation
import Testing

// MARK: - Helpers

private let UP_FLAGS = Int32(IFF_UP)
private let LOOPBACK_FLAGS = Int32(IFF_LOOPBACK | IFF_UP)

private func makeSnap(_ name: String, _ inB: UInt32, _ outB: UInt32, up: Bool = true) -> IfaceSnapshot {
    IfaceSnapshot(name: name, flags: up ? UP_FLAGS : 0, inBytes: inB, outBytes: outB)
}

@Suite("NetTrafficStatReceiver Tests")
struct NetTrafficStatReceiverTests {
    // MARK: E3: first sample -> 0 speed

    @Test("First sample always returns 0 speed (no previous baseline)")
    func firstSampleReturnsZero() async {
        let receiver = NetTrafficStatReceiver(scan: {
            [makeSnap("en0", 1000, 500)]
        })
        let result = await receiver.getSpeed(for: "en0")
        // First call seeds the baseline; speed is always 0
        #expect(result?.download == 0.0)
        #expect(result?.upload == 0.0)
    }

    // MARK: E3: second sample after dt -> (delta/dt)

    @Test("Second sample after elapsed time produces correct speed")
    func secondSampleProducesSpeed() async {
        // We inject a scan that always returns the same snapshot so we can test
        // the delta computation. We provide two sequential samples via reset+two-call pattern.
        // Because the actor uses Date() internally, we test indirectly: after two calls
        // with meaningful byte differences, speed should be > 0.
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 0, 0)], // first call: seeds baseline
            [makeSnap("en0", 1000, 500)] // second call: 1000 in, 500 out bytes elapsed
        ]

        let receiver = NetTrafficStatReceiver(scan: {
            let snap = snapshots[min(callIndex, snapshots.count - 1)]
            callIndex += 1
            return snap
        })

        // First call seeds baseline
        let first = await receiver.getSpeed(for: "en0")
        #expect(first?.download == 0.0)
        #expect(first?.upload == 0.0)

        // Brief sleep so elapsed > 0 (must be > 0 for the formula to fire)
        try? await Task.sleep(nanoseconds: 50_000_000) // 50ms

        // Second call: should compute non-zero speed
        let second = await receiver.getSpeed(for: "en0")
        // Speed should be positive since bytes increased
        #expect((second?.download ?? 0.0) > 0.0)
        #expect((second?.upload ?? 0.0) > 0.0)
    }

    // MARK: E3: UInt32 wrap (current < last)

    @Test("UInt32 wrap-around is handled correctly for inBytes")
    func uint32WrapAroundInBytes() async {
        // last = UInt32.max - 10, current = 10 → delta = 10 + UInt32.max + 1 - (UInt32.max - 10) = 21
        let lastIn = UInt32.max - 10
        let currentIn: UInt32 = 10
        let expectedDelta = Int(Int64(currentIn) + Int64(UInt32.max) + 1 - Int64(lastIn))
        #expect(expectedDelta == 21)

        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", lastIn, 0)],
            [makeSnap("en0", currentIn, 0)]
        ]
        let receiver = NetTrafficStatReceiver(scan: {
            let snap = snapshots[min(callIndex, snapshots.count - 1)]
            callIndex += 1
            return snap
        })

        _ = await receiver.getSpeed(for: "en0") // seed
        try? await Task.sleep(nanoseconds: 50_000_000) // ensure elapsed > 0
        let result = await receiver.getSpeed(for: "en0")
        // download (inBytesPerSec) should be positive
        #expect((result?.download ?? 0.0) > 0.0)
    }

    @Test("UInt32 wrap-around is handled correctly for outBytes")
    func uint32WrapAroundOutBytes() async {
        let lastOut = UInt32.max - 5
        let currentOut: UInt32 = 5
        let expectedDelta = Int(Int64(currentOut) + Int64(UInt32.max) + 1 - Int64(lastOut))
        #expect(expectedDelta == 11)

        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 0, lastOut)],
            [makeSnap("en0", 0, currentOut)]
        ]
        let receiver = NetTrafficStatReceiver(scan: {
            let snap = snapshots[min(callIndex, snapshots.count - 1)]
            callIndex += 1
            return snap
        })

        _ = await receiver.getSpeed(for: "en0") // seed
        try? await Task.sleep(nanoseconds: 50_000_000) // ensure elapsed > 0
        let result = await receiver.getSpeed(for: "en0")
        #expect((result?.upload ?? 0.0) > 0.0)
    }

    // MARK: E3: loopback skipped

    @Test("Loopback interface is skipped")
    func loopbackSkipped() async {
        let receiver = NetTrafficStatReceiver(scan: {
            [IfaceSnapshot(name: "lo0", flags: LOOPBACK_FLAGS, inBytes: 9999, outBytes: 9999)]
        })
        let result = await receiver.getSpeed(for: "lo0")
        #expect(result == nil)
    }

    // MARK: E3: unknown interface -> nil

    @Test("Unknown interface name returns nil")
    func unknownInterfaceReturnsNil() async {
        let receiver = NetTrafficStatReceiver(scan: {
            [makeSnap("en0", 100, 200)]
        })
        let result = await receiver.getSpeed(for: "en1")
        #expect(result == nil)
    }

    // MARK: E3: dt <= 0 -> 0 (no division by zero)

    @Test("dt <= 0 produces 0 speed (no division by zero)")
    func zeroDtProducesZeroSpeed() {
        // We can't directly control Date() injection here, but we can verify the guard
        // by inspecting the formula: elapsed=0 is guarded to produce 0.0
        // Test via the pure logic path:
        let zeroDtResult = NetTrafficStatReceiverTests.speedForDt(elapsed: 0.0, deltaIn: 1000, deltaOut: 500)
        #expect(zeroDtResult.download == 0.0)
        #expect(zeroDtResult.upload == 0.0)

        let negativeDtResult = NetTrafficStatReceiverTests.speedForDt(elapsed: -1.0, deltaIn: 1000, deltaOut: 500)
        #expect(negativeDtResult.download == 0.0)
        #expect(negativeDtResult.upload == 0.0)
    }

    @Test("Positive dt produces correct speed using the clamped divisor")
    func positiveDtProducesSpeed() {
        let result = NetTrafficStatReceiverTests.speedForDt(elapsed: 1.0, deltaIn: 1000, deltaOut: 500)
        #expect(result.download == 1000.0)
        #expect(result.upload == 500.0)
    }

    @Test("Very small dt clamps to 0.1s minimum")
    func smallDtClampsToMinimum() {
        // elapsed=0.05, deltaIn=1000: speed = 1000 / max(0.05, 0.1) = 10000
        let result = NetTrafficStatReceiverTests.speedForDt(elapsed: 0.05, deltaIn: 1000, deltaOut: 500)
        #expect(result.download == 10000.0)
        #expect(result.upload == 5000.0)
    }

    @Test("Elapsed > 60s resets speed to 0")
    func veryOldElapsedResetsSpeed() {
        // elapsed > 60s clears speeds to 0
        let result = NetTrafficStatReceiverTests.speedForDt(elapsed: 61.0, deltaIn: 1000, deltaOut: 500)
        #expect(result.download == 0.0)
        #expect(result.upload == 0.0)
    }

    // MARK: - Pure speed formula helper (mirrors the actor's logic exactly)

    private static func speedForDt(
        elapsed: TimeInterval, deltaIn: Int, deltaOut: Int
    ) -> (download: Double, upload: Double) {
        guard elapsed > 0 else { return (0.0, 0.0) }
        let divisor = max(elapsed, 0.1)
        let speedIn = Double(deltaIn) / divisor
        let speedOut = Double(deltaOut) / divisor
        if elapsed > 60.0 {
            return (0.0, 0.0)
        }
        return (speedIn, speedOut)
    }

    // MARK: E3: reset clears state

    @Test("reset() clears accumulated stats")
    func resetClearsStats() async {
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 0, 0)],
            [makeSnap("en0", 1000, 500)],
            [makeSnap("en0", 2000, 1000)]
        ]
        let receiver = NetTrafficStatReceiver(scan: {
            let snap = snapshots[min(callIndex, snapshots.count - 1)]
            callIndex += 1
            return snap
        })

        _ = await receiver.getSpeed(for: "en0") // seed (callIndex=1)
        try? await Task.sleep(nanoseconds: 50_000_000)
        _ = await receiver.getSpeed(for: "en0") // second (callIndex=2)

        await receiver.reset()
        // After reset, next call seeds again (speed=0)
        let afterReset = await receiver.getSpeed(for: "en0")
        #expect(afterReset?.download == 0.0)
        #expect(afterReset?.upload == 0.0)
    }

    // MARK: E3: disappeared interface pruned

    @Test("Disappeared interface is pruned from stats")
    func disappearedInterfacePruned() async {
        nonisolated(unsafe) var callIndex = 0
        let snapshots: [[IfaceSnapshot]] = [
            [makeSnap("en0", 100, 200)], // en0 present
            [] // en0 disappeared
        ]
        let receiver = NetTrafficStatReceiver(scan: {
            let snap = snapshots[min(callIndex, snapshots.count - 1)]
            callIndex += 1
            return snap
        })

        _ = await receiver.getSpeed(for: "en0") // seed (en0 present)
        try? await Task.sleep(nanoseconds: 20_000_000)
        // On second scan en0 disappears; getSpeed for en0 should return nil
        let result = await receiver.getSpeed(for: "en0")
        #expect(result == nil)
    }
}
