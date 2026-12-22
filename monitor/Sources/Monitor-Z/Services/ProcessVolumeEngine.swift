import Foundation
import os

@MainActor
final class ProcessVolumeEngine {
    static let shared = ProcessVolumeEngine()
    nonisolated static let maxVolume = 2.0
    private var engines: [String: ProcessGainRendering] = [:]
    private var buildTokens: [String: UUID] = [:]
    private var pendingRequests: [String: VolumeRequest] = [:]
    private let queue: DispatchQueue
    // A3: injectable factory and queue for testability
    private let rendererFactory: @Sendable (_ audioObjectIDs: [UInt32], _ gain: Float) -> ProcessGainRendering?
    /// Persisted per-target volume, read from the same store the audio mixer catalog uses.
    /// Used to re-apply the user's setting after a target's AudioObjectIDs change (the engine is rebuilt then).
    private let volumeLookup: ((String) -> Double)?
    private let defaultOutputUIDProvider: @Sendable () -> String?
    /// Fired only when a volume has actually been applied (existing renderer updated, renderer
    /// build succeeded, or passthrough stop), never for a failed/fire-and-forget build. The catalog
    /// persists preferences from this callback so a failed build cannot resurrect itself on refresh.
    /// Lock-backed so the (actor-isolated) catalog can install it synchronously at init.
    private let appliedCallback = OSAllocatedUnfairLock<(@Sendable (String, Double) -> Void)?>(initialState: nil)

    nonisolated var onVolumeApplied: (@Sendable (String, Double) -> Void)? {
        get { appliedCallback.withLock { $0 } }
        set { appliedCallback.withLock { $0 = newValue } }
    }

    // A3: Keep shared behaviour identical
    static func makeLiveFactory() -> @Sendable (_ audioObjectIDs: [UInt32], _ gain: Float) -> ProcessGainRendering? {
        { audioObjectIDs, gain in
            ProcessGainRenderer(
                audioObjectIDs: audioObjectIDs,
                gain: gain,
                maxGain: Float(ProcessVolumeEngine.maxVolume)
            )
        }
    }

    convenience init() {
        let store = AudioVolumePreferenceStore()
        self.init(
            queue: DispatchQueue(
                label: "com.elegracer.monitor-z.process-volume",
                qos: .userInitiated
            ),
            rendererFactory: ProcessVolumeEngine.makeLiveFactory(),
            volumeLookup: { store.volume(for: $0, maxVolume: ProcessVolumeEngine.maxVolume) }
        )
    }

    init(
        queue: DispatchQueue,
        rendererFactory: @escaping @Sendable (_ audioObjectIDs: [UInt32], _ gain: Float) -> ProcessGainRendering?,
        volumeLookup: ((String) -> Double)? = nil,
        defaultOutputUIDProvider: @escaping @Sendable ()
            -> String? = { ProcessGainRenderer.currentDefaultOutputDeviceUID() }
    ) {
        self.queue = queue
        self.rendererFactory = rendererFactory
        self.volumeLookup = volumeLookup
        self.defaultOutputUIDProvider = defaultOutputUIDProvider
    }

    func apply(volume: Double, targetID: String, audioObjectIDs: [UInt32]) {
        let clamped = Self.clamp(volume)
        if audioObjectIDs.isEmpty {
            pendingRequests.removeValue(forKey: targetID)
            stop(targetID: targetID)
            return
        }
        if isPassthrough(clamped) {
            pendingRequests.removeValue(forKey: targetID)
            stop(targetID: targetID)
            onVolumeApplied?(targetID, clamped)
            return
        }

        if let engine = engines[targetID], engine.audioObjectIDs == audioObjectIDs {
            engine.gain = Float(clamped)
            onVolumeApplied?(targetID, clamped)
            return
        }

        if buildTokens[targetID] != nil {
            pendingRequests[targetID] = VolumeRequest(volume: clamped, audioObjectIDs: audioObjectIDs)
            return
        }

        stop(targetID: targetID)
        startRendererBuild(volume: clamped, targetID: targetID, audioObjectIDs: audioObjectIDs)
    }

    private func startRendererBuild(volume: Double, targetID: String, audioObjectIDs: [UInt32]) {
        let token = UUID()
        buildTokens[targetID] = token
        let factory = rendererFactory
        queue.async { [weak self] in
            let renderer = factory(audioObjectIDs, Float(volume))
            guard let renderer else {
                logger.warning("Process volume renderer could not start for \(targetID)")
                DispatchQueue.main.async {
                    guard let self, self.buildTokens[targetID] == token else { return }
                    self.buildTokens.removeValue(forKey: targetID)
                    // Process any pending request that arrived during build failure
                    if let pending = self.pendingRequests.removeValue(forKey: targetID) {
                        self.apply(
                            volume: pending.volume,
                            targetID: targetID,
                            audioObjectIDs: pending.audioObjectIDs
                        )
                    }
                }
                return
            }

            DispatchQueue.main.async {
                guard let self else {
                    renderer.stop()
                    return
                }

                guard self.buildTokens[targetID] == token else {
                    self.stopOffMain(renderer)
                    return
                }

                self.buildTokens.removeValue(forKey: targetID)
                let pending = self.pendingRequests.removeValue(forKey: targetID)
                var effectiveVolume = volume
                if let pending {
                    guard pending.audioObjectIDs == renderer.audioObjectIDs,
                          !self.isPassthrough(pending.volume)
                    else {
                        self.stopOffMain(renderer)
                        self.apply(volume: pending.volume, targetID: targetID, audioObjectIDs: pending.audioObjectIDs)
                        return
                    }
                    renderer.gain = Float(pending.volume)
                    effectiveVolume = pending.volume
                } else {
                    renderer.gain = Float(volume)
                }
                self.engines[targetID] = renderer
                // Build succeeded: only now may the volume be persisted (see `onVolumeApplied`).
                self.onVolumeApplied?(targetID, Self.clamp(effectiveVolume))
            }
        }
    }

    /// Drops engines whose target is no longer active or whose audio object IDs changed, and forgets in-flight builds
    /// for targets that are gone. For a still-active target with an in-flight build, a queued request keeps the
    /// freshest audio object IDs so the build completion rebuilds with them (see `startRendererBuild`).
    ///
    /// A target whose IDs changed keeps playing, so its engine is rebuilt immediately with the persisted volume:
    /// otherwise the rebuilt renderer would start at 100% while the UI still shows the user's setting.
    func reconcile(activeTargets: [String: [UInt32]]) {
        // Remove engines for targets no longer active, whose audio object IDs changed, or whose
        // built-against default output device is no longer the current default output (e.g.
        // AirPods disconnected): stopping here lets the restore below rebuild on the new device
        // with the persisted gain instead of staying silent on the old aggregate device.
        let currentOutputUID = defaultOutputUIDProvider()
        for (targetID, engine) in Array(engines) where activeTargets[targetID] != engine.audioObjectIDs
            || Self.isStaleOutputDevice(engine.outputDeviceUID, currentOutputUID: currentOutputUID)
        {
            engines.removeValue(forKey: targetID)
            stopOffMain(engine)
        }

        // Re-apply the persisted volume for still-active targets whose engine was just dropped.
        for (targetID, currentIDs) in activeTargets {
            guard engines[targetID] == nil, buildTokens[targetID] == nil,
                  let volume = restoredVolume(for: targetID) else { continue }
            apply(volume: volume, targetID: targetID, audioObjectIDs: currentIDs)
        }

        // Cancel in-flight builds for targets no longer active
        for targetID in Array(buildTokens.keys) where activeTargets[targetID] == nil {
            buildTokens.removeValue(forKey: targetID)
            pendingRequests.removeValue(forKey: targetID)
        }

        // Still-active target with an in-flight build and a queued request: refresh the IDs of that request.
        for (targetID, currentIDs) in activeTargets {
            guard buildTokens[targetID] != nil else { continue }
            if let pending = pendingRequests[targetID], pending.audioObjectIDs != currentIDs {
                pendingRequests[targetID] = VolumeRequest(volume: pending.volume, audioObjectIDs: currentIDs)
            }
        }
    }

    func stopAll() {
        for engine in engines.values {
            stopOffMain(engine)
        }
        engines.removeAll()
        buildTokens.removeAll()
        pendingRequests.removeAll()
    }

    private func stop(targetID: String) {
        buildTokens.removeValue(forKey: targetID)
        pendingRequests.removeValue(forKey: targetID)
        if let engine = engines.removeValue(forKey: targetID) {
            stopOffMain(engine)
        }
    }

    private func stopOffMain(_ engine: ProcessGainRendering) {
        queue.async {
            engine.stop()
        }
    }

    /// True only when both UIDs are known and differ; unknown (test fakes) never invalidate.
    static func isStaleOutputDevice(_ builtUID: String?, currentOutputUID: String?) -> Bool {
        guard let builtUID, let currentOutputUID else { return false }
        return builtUID != currentOutputUID
    }

    private func isPassthrough(_ volume: Double) -> Bool {
        VolumeMath.isPassthrough(volume)
    }

    /// Persisted volume for `targetID`, clamped to the supported range.
    /// `nil` when no store is wired (keeps reconcile a pure stop/start bookkeeper in tests without a store).
    private func restoredVolume(for targetID: String) -> Double? {
        Self.restoredVolume(for: targetID, lookup: volumeLookup)
    }

    /// Pure decision helper: the volume to re-apply after an engine rebuild, or `nil` when nothing is stored.
    static func restoredVolume(for targetID: String, lookup: ((String) -> Double)?) -> Double? {
        guard let lookup else { return nil }
        let stored = lookup(targetID)
        guard stored.isFinite else { return nil }
        return clamp(stored)
    }

    static func clamp(_ volume: Double) -> Double {
        VolumeMath.clamp(volume, maxVolume: maxVolume)
    }
}

private struct VolumeRequest {
    let volume: Double
    let audioObjectIDs: [UInt32]
}
