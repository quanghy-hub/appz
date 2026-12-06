import Foundation
import Testing

// MARK: - Fake renderer for testing ProcessVolumeEngine (A3)

final class FakeRenderer: ProcessGainRendering, @unchecked Sendable {
    let audioObjectIDs: [UInt32]
    var gain: Float
    private var _stopCount = 0
    private var lock = NSLock()

    init(audioObjectIDs: [UInt32], gain: Float) {
        self.audioObjectIDs = audioObjectIDs.sorted()
        self.gain = gain
    }

    func stop() {
        lock.lock()
        defer { lock.unlock() }
        _stopCount += 1
    }

    var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _stopCount > 0
    }
}

/// Thread-safe tracker used by factory closures (which are @Sendable).
final class RendererTracker: @unchecked Sendable {
    private var _renderers: [FakeRenderer] = []
    private var _buildCount = 0
    private var _nilCount = 0
    private var _lastGain: Float = 0
    private var lock = NSLock()

    var buildCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _buildCount
    }

    var nilCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _nilCount
    }

    var renderers: [FakeRenderer] {
        lock.lock()
        defer { lock.unlock() }
        return _renderers
    }

    var lastGain: Float {
        lock.lock()
        defer { lock.unlock() }
        return _lastGain
    }

    var last: FakeRenderer? {
        lock.lock()
        defer { lock.unlock() }
        return _renderers.last
    }

    func record(_ r: FakeRenderer) {
        lock.lock()
        defer { lock.unlock() }
        _renderers.append(r)
        _buildCount += 1
        _lastGain = r.gain
    }

    func recordNil() {
        lock.lock()
        defer { lock.unlock() }
        _nilCount += 1
    }
}

/// Synchronization gate to deterministically pause the factory closure while in-flight.
final class BuildGate: @unchecked Sendable {
    private let condition = NSCondition()
    private var _entered = false
    private var _opened = false

    func enterAndWait() {
        condition.lock()
        _entered = true
        condition.broadcast()
        while !_opened {
            condition.wait()
        }
        condition.unlock()
    }

    func waitUntilEntered() {
        condition.lock()
        while !_entered {
            condition.wait()
        }
        condition.unlock()
    }

    func open() {
        condition.lock()
        _opened = true
        condition.broadcast()
        condition.unlock()
    }
}

// MARK: - ProcessVolumeEngine tests (A1, A3)

/// Create a fresh background build queue.
/// Factory runs off-main so the DispatchQueue.main.async delivery in startRendererBuild
/// is processed by await-based suspension (which yields the main actor executor).
@MainActor
private func makeBuildQueue() -> DispatchQueue {
    DispatchQueue(label: "test-build-\(UUID())", qos: .userInitiated)
}

/// Create an engine with a fake factory.
@MainActor
private func makeEngine(
    tracker: RendererTracker,
    queue: DispatchQueue,
    failFirst: Int = 0,
    gate: BuildGate? = nil,
    volumeLookup: ((String) -> Double)? = nil
) -> ProcessVolumeEngine {
    final class FailState: @unchecked Sendable {
        private var _count = 0
        private var lock = NSLock()
        let failFirst: Int
        init(failFirst: Int) {
            self.failFirst = failFirst
        }

        func shouldFail() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if _count < failFirst {
                _count += 1
                return true
            }
            return false
        }
    }
    let fail = FailState(failFirst: failFirst)
    return ProcessVolumeEngine(
        queue: queue,
        rendererFactory: { ids, gain in
            gate?.enterAndWait()
            if fail.shouldFail() {
                tracker.recordNil()
                return nil
            }
            let r = FakeRenderer(audioObjectIDs: ids, gain: gain)
            tracker.record(r)
            return r
        },
        volumeLookup: volumeLookup
    )
}

/// Flushes pending asynchronous blocks between the background serial queue and main queue.
@MainActor
private func drain(queue: DispatchQueue) async {
    for _ in 0 ..< 2 {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume()
            }
        }
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
    }
}

@Suite("ProcessVolumeEngine Tests")
@MainActor
struct ProcessVolumeEngineTests {
    @Test("Clamp normal value")
    func clampNormal() {
        #expect(ProcessVolumeEngine.clamp(1.0) == 1.0)
    }

    @Test("Clamp zero value")
    func clampZero() {
        #expect(ProcessVolumeEngine.clamp(0.0) == 0.0)
    }

    @Test("Clamp max value")
    func clampMax() {
        #expect(ProcessVolumeEngine.clamp(2.0) == 2.0)
    }

    @Test("Clamp over max value")
    func clampOverMax() {
        #expect(ProcessVolumeEngine.clamp(3.0) == 2.0)
    }

    @Test("Clamp negative value")
    func clampNegative() {
        #expect(ProcessVolumeEngine.clamp(-1.0) == 0.0)
    }

    @Test("Clamp NaN")
    func clampNaN() {
        #expect(ProcessVolumeEngine.clamp(.nan) == 1.0)
    }

    @Test("Clamp infinity")
    func clampInfinity() {
        #expect(ProcessVolumeEngine.clamp(.infinity) == 1.0)
    }

    // A3: Passthrough volume (~1.0) builds nothing and stops an existing renderer
    @Test("Passthrough volume stops existing renderer and builds nothing")
    func passthroughStopsExisting() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q)

        engine.apply(volume: 0.5, targetID: "app:com.test", audioObjectIDs: [1, 2])
        let built = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(built)
        await drain(queue: q)
        let renderer = try #require(tracker.last)

        // Apply passthrough: triggers stop(targetID:) which calls stopOffMain
        engine.apply(volume: 1.0, targetID: "app:com.test", audioObjectIDs: [1, 2])
        let stopped = await TestHelpers.eventually { renderer.isStopped }
        #expect(stopped)
        #expect(tracker.buildCount == 1)
    }

    // A3: Non-passthrough builds exactly one renderer
    @Test("Non-passthrough volume builds exactly one renderer")
    func nonPassthroughBuildsOne() async {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q)

        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [10])
        let built = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(built)
        #expect(tracker.last?.gain == 0.5)
    }

    // A3: Second apply with same IDs updates gain without rebuilding
    @Test("Second apply with same IDs updates gain without rebuild")
    func secondApplyUpdateGain() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q)

        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [10])
        let built = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(built)
        await drain(queue: q)
        let renderer = try #require(tracker.last)

        engine.apply(volume: 0.3, targetID: "t1", audioObjectIDs: [10])
        #expect(tracker.buildCount == 1)
        #expect(renderer.gain == Float(0.3))
    }

    // A3: NaN volume clamps to 1.0 (passthrough) and stops any existing renderer
    @Test("NaN volume clamps to passthrough and stops renderer")
    func nanVolumeClampsToPassthrough() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q)

        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [1])
        let built = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(built)
        await drain(queue: q)
        let r = try #require(tracker.last)

        engine.apply(volume: .nan, targetID: "t1", audioObjectIDs: [1])
        let stopped = await TestHelpers.eventually { r.isStopped }
        #expect(stopped)
    }

    // A3: Infinite volume clamps to 1.0 (passthrough)
    @Test("Infinite volume clamps to passthrough")
    func infiniteVolumeClampsToPassthrough() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q)

        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [1])
        let built = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(built)
        await drain(queue: q)
        let r = try #require(tracker.last)

        engine.apply(volume: .infinity, targetID: "t1", audioObjectIDs: [1])
        let stopped = await TestHelpers.eventually { r.isStopped }
        #expect(stopped)
    }

    // A3: Volume above maxVolume is clamped to maxVolume
    @Test("Volume above maxVolume is clamped")
    func volumeAboveMaxClamped() async {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q)

        engine.apply(volume: 99.0, targetID: "t1", audioObjectIDs: [1])
        let built = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(built)
        #expect(tracker.lastGain == Float(ProcessVolumeEngine.maxVolume))
    }

    // A3: stopAll stops all renderers
    @Test("stopAll stops all renderers")
    func stopAllStopsRenderers() async {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q)

        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [1])
        engine.apply(volume: 0.5, targetID: "t2", audioObjectIDs: [2])
        let built = await TestHelpers.eventually { tracker.buildCount >= 2 }
        #expect(built)
        await drain(queue: q)

        engine.stopAll()
        let allStopped = await TestHelpers.eventually { tracker.renderers.allSatisfy(\.isStopped) }
        #expect(allStopped)
    }

    // A3: Factory returning nil does not crash and allows retry on next apply
    @Test("Factory returning nil does not crash and allows retry")
    func factoryNilNoCrash() async {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q, failFirst: 1)

        // First call: factory returns nil
        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [1])

        let nilRecorded = await TestHelpers.eventually {
            tracker.nilCount >= 1
        }
        #expect(nilRecorded, "First factory build should fail and record nil")
        #expect(tracker.buildCount == 0, "No renderer should have been built when factory returned nil")

        // Second call: factory succeeds
        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [1])
        let built = await TestHelpers.eventually {
            tracker.buildCount >= 1
        }
        #expect(built, "Engine should allow a fresh apply after factory returns nil")
        #expect(tracker.buildCount == 1)
    }

    // A3: Two quick applies for one target start only one build
    @Test("Two rapid applies for same target start only one build")
    func twoRapidAppliesOnesBuild() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let gate = BuildGate()
        let engine = makeEngine(tracker: tracker, queue: q, gate: gate)

        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [1])
        gate.waitUntilEntered()

        engine.apply(volume: 0.4, targetID: "t1", audioObjectIDs: [1])
        gate.open()

        let reached = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(reached)
        await drain(queue: q)

        let renderer = try #require(tracker.last)
        #expect(tracker.buildCount == 1)
        #expect(renderer.gain == Float(0.4))
    }

    // A1: reconcile for inactive target stops engine
    @Test("reconcile removes inactive target engine")
    func reconcileRemovesInactive() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q)

        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [1])
        let built = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(built)
        await drain(queue: q)
        let r = try #require(tracker.last)

        // Reconcile with no active targets: stopOffMain dispatches to q
        engine.reconcile(activeTargets: [:])
        let stopped = await TestHelpers.eventually { r.isStopped }
        #expect(stopped)
    }

    // A1: reconcile for active target with same IDs keeps engine
    @Test("reconcile keeps active target with matching IDs")
    func reconcileKeepsActive() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q)

        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [1, 2])
        let built = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(built)
        await drain(queue: q)
        let r = try #require(tracker.last)

        engine.reconcile(activeTargets: ["t1": [1, 2]])
        await drain(queue: q)
        #expect(!r.isStopped)
    }

    // A1: reconcile for active target with changed IDs stops old engine
    @Test("reconcile with changed IDs stops old renderer")
    func reconcileChangedIDsStopsOld() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q)

        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [1])
        let built = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(built)
        await drain(queue: q)
        let first = try #require(tracker.last)

        // Reconcile with changed IDs — the engine for [1] should be stopped
        engine.reconcile(activeTargets: ["t1": [2]])
        let stopped = await TestHelpers.eventually { first.isStopped }
        #expect(stopped)
    }

    // A1: after reconcile with changed IDs + new apply, a fresh renderer is built
    @Test("After reconcile with changed IDs, new apply builds fresh renderer with new IDs")
    func reconcileChangedIDsThenApplyBuildsNew() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q)

        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [1])
        let first = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(first)
        await drain(queue: q)

        engine.reconcile(activeTargets: ["t1": [2]])
        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [2])
        let second = await TestHelpers.eventually { tracker.buildCount >= 2 }
        #expect(second)
        await drain(queue: q)

        let last = try #require(tracker.last)
        #expect(last.audioObjectIDs == [2])
        #expect(last.isStopped == false)
    }

    // MARK: - Persisted volume restore (fix 2)

    @Test("restoredVolume: no store means no restore")
    func restoredVolumeWithoutStore() {
        #expect(ProcessVolumeEngine.restoredVolume(for: "t1", lookup: nil) == nil)
    }

    @Test("restoredVolume: clamps and rejects non-finite stored values")
    func restoredVolumeClamps() {
        #expect(ProcessVolumeEngine.restoredVolume(for: "t1", lookup: { _ in 0.4 }) == 0.4)
        #expect(ProcessVolumeEngine.restoredVolume(for: "t1", lookup: { _ in 5.0 }) == ProcessVolumeEngine.maxVolume)
        #expect(ProcessVolumeEngine.restoredVolume(for: "t1", lookup: { _ in -1.0 }) == 0.0)
        #expect(ProcessVolumeEngine.restoredVolume(for: "t1", lookup: { _ in .nan }) == nil)
        #expect(ProcessVolumeEngine.restoredVolume(for: "t1", lookup: { _ in .infinity }) == nil)
    }

    @Test("reconcile re-applies the persisted volume when audio object IDs change")
    func reconcileReappliesPersistedVolume() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q, volumeLookup: { id in id == "t1" ? 0.4 : 1.0 })

        engine.apply(volume: 0.4, targetID: "t1", audioObjectIDs: [1])
        let firstBuild = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(firstBuild)
        await drain(queue: q)
        let first = try #require(tracker.last)

        // The app keeps playing but gets a new audio object id: the engine is rebuilt and must not
        // fall back to 100% while the mixer UI still shows 40%.
        engine.reconcile(activeTargets: ["t1": [2]])
        let rebuilt = await TestHelpers.eventually { tracker.buildCount >= 2 }
        #expect(rebuilt, "Reconcile must rebuild the renderer for a still-active target with changed IDs")
        await drain(queue: q)

        let second = try #require(tracker.last)
        #expect(first.isStopped)
        #expect(second.audioObjectIDs == [2])
        #expect(second.gain == Float(0.4), "Rebuilt renderer must keep the persisted volume, got \(second.gain)")
    }

    @Test("reconcile does not rebuild when the persisted volume is passthrough")
    func reconcilePassthroughDoesNotRebuild() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q, volumeLookup: { _ in 1.0 })

        engine.apply(volume: 0.4, targetID: "t1", audioObjectIDs: [1])
        let firstBuild = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(firstBuild)
        await drain(queue: q)
        let first = try #require(tracker.last)

        engine.reconcile(activeTargets: ["t1": [2]])
        let stopped = await TestHelpers.eventually { first.isStopped }
        #expect(stopped)
        await drain(queue: q)
        #expect(tracker.buildCount == 1, "A 100% preference needs no renderer, so no rebuild")
    }

    @Test("reconcile never rebuilds a target that is gone")
    func reconcileGoneTargetDoesNotRebuild() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q, volumeLookup: { _ in 0.4 })

        engine.apply(volume: 0.4, targetID: "t1", audioObjectIDs: [1])
        let firstBuild = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(firstBuild)
        await drain(queue: q)
        let first = try #require(tracker.last)

        engine.reconcile(activeTargets: [:])
        let stopped = await TestHelpers.eventually { first.isStopped }
        #expect(stopped)
        await drain(queue: q)
        #expect(tracker.buildCount == 1)
    }

    // A1: After in-flight build completes, active target has exactly one renderer
    @Test("After build completes, active target has exactly one renderer")
    func buildCompletionLeavesOneRenderer() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let engine = makeEngine(tracker: tracker, queue: q)

        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [1])
        let reached = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(reached)
        await drain(queue: q)

        let last = try #require(tracker.last)
        #expect(tracker.buildCount == 1)
        #expect(last.isStopped == false)
    }

    // A1: When in-flight build completes but pending has different IDs,
    // the original renderer is discarded and a new build is started.
    @Test("Build with pending different IDs discards renderer and re-applies")
    func buildCompletionPendingDifferentIDsRebuilds() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let gate = BuildGate()
        let engine = makeEngine(tracker: tracker, queue: q, gate: gate)

        // First apply: starts a build for [1]
        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [1])
        // Before the build completes, queue a pending request with different IDs [2]
        gate.waitUntilEntered()
        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [2])
        gate.open()

        // Wait for two builds: first for [1] (which gets discarded), second for [2]
        let done = await TestHelpers.eventually { tracker.buildCount >= 2 }
        #expect(done)
        await drain(queue: q)

        // The first renderer (IDs=[1]) should have been stopped
        let first = try #require(tracker.renderers.first)
        #expect(first.isStopped == true)
        // The last renderer should have IDs=[2] and be active
        let last = try #require(tracker.last)
        #expect(last.audioObjectIDs == [2])
        #expect(last.isStopped == false)
    }

    // A1: When in-flight build completes but pending is passthrough,
    // the original renderer is discarded and no new build is started.
    @Test("Build with pending passthrough discards renderer and stops")
    func buildCompletionPendingPassthroughDiscards() async throws {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let gate = BuildGate()
        let engine = makeEngine(tracker: tracker, queue: q, gate: gate)

        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [1])
        gate.waitUntilEntered()

        // The passthrough apply calls stop(targetID:) which removes the token.
        // The in-flight build completion will see token mismatch and stop the renderer.
        engine.apply(volume: 1.0, targetID: "t1", audioObjectIDs: [1])
        gate.open()

        let built = await TestHelpers.eventually { tracker.buildCount >= 1 }
        #expect(built)
        let r = try #require(tracker.last)
        // Renderer should be stopped since passthrough cancelled the build
        let stopped = await TestHelpers.eventually { r.isStopped }
        #expect(stopped)
    }

    // A1: stopAll during in-flight build clears tokens and pending,
    // and when build completes the renderer is immediately stopped.
    @Test("stopAll during in-flight build cleans up correctly")
    func stopAllDuringBuild() async {
        let tracker = RendererTracker()
        let q = makeBuildQueue()
        let gate = BuildGate()
        let engine = makeEngine(tracker: tracker, queue: q, gate: gate)

        engine.apply(volume: 0.5, targetID: "t1", audioObjectIDs: [1])

        // Deterministically wait until factory has entered and is in-flight
        gate.waitUntilEntered()

        // stopAll while factory is held in-flight
        engine.stopAll()

        // Release factory to complete
        gate.open()

        // When the build completes on main, it sees the token was cancelled and stops the renderer
        let stopped = await TestHelpers.eventually {
            tracker.renderers.count == 1 && tracker.renderers[0].isStopped
        }
        #expect(stopped, "Renderer built in-flight should be stopped when stopAll was called")
        #expect(tracker.renderers.count == 1)
        #expect(tracker.renderers.first?.isStopped == true)
    }
}
