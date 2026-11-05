import Foundation

@MainActor
final class ProcessVolumeEngine {
    static let shared = ProcessVolumeEngine()
    nonisolated static let maxVolume = 2.0
    /// Volume within 0.5% of 1.0 is considered passthrough (no processing needed)
    private static let passthroughThreshold = 0.005

    private var engines: [String: ProcessGainRendering] = [:]
    private var buildTokens: [String: UUID] = [:]
    private var pendingRequests: [String: VolumeRequest] = [:]
    private let queue: DispatchQueue
    // A3: injectable factory and queue for testability
    private let rendererFactory: @Sendable (_ audioObjectIDs: [UInt32], _ gain: Float) -> ProcessGainRendering?

    // A3: Keep shared behaviour identical
    static func makeLiveFactory() -> @Sendable (_ audioObjectIDs: [UInt32], _ gain: Float) -> ProcessGainRendering? {
        { audioObjectIDs, gain in
            guard #available(macOS 14.4, *) else { return nil }
            return ProcessGainRenderer(
                audioObjectIDs: audioObjectIDs,
                gain: gain,
                maxGain: Float(ProcessVolumeEngine.maxVolume)
            )
        }
    }

    convenience init() {
        self.init(
            queue: DispatchQueue(
                label: "com.elegracer.NetSpeedMonitor.process-volume",
                qos: .userInitiated
            ),
            rendererFactory: ProcessVolumeEngine.makeLiveFactory()
        )
    }

    init(
        queue: DispatchQueue,
        rendererFactory: @escaping @Sendable (_ audioObjectIDs: [UInt32], _ gain: Float) -> ProcessGainRendering?
    ) {
        self.queue = queue
        self.rendererFactory = rendererFactory
    }

    func apply(volume: Double, targetID: String, audioObjectIDs: [UInt32]) {
        let clamped = Self.clamp(volume)
        if isPassthrough(clamped) || audioObjectIDs.isEmpty {
            pendingRequests.removeValue(forKey: targetID)
            stop(targetID: targetID)
            return
        }

        if let engine = engines[targetID], engine.audioObjectIDs == audioObjectIDs {
            engine.gain = Float(clamped)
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
                if let pending {
                    guard pending.audioObjectIDs == renderer.audioObjectIDs,
                          !self.isPassthrough(pending.volume)
                    else {
                        self.stopOffMain(renderer)
                        self.apply(volume: pending.volume, targetID: targetID, audioObjectIDs: pending.audioObjectIDs)
                        return
                    }
                    renderer.gain = Float(pending.volume)
                } else {
                    renderer.gain = Float(volume)
                }
                self.engines[targetID] = renderer
            }
        }
    }

    /// A1 fix: reconcile correctly handles in-flight builds for still-active targets.
    /// After reconcile + build completion:
    /// - active target with same IDs: existing engine kept (or build completes normally)
    /// - active target with changed IDs: build token cancelled; a new build is started via apply
    /// - inactive target: engine stopped; in-flight build token invalidated
    func reconcile(activeTargets: [String: [UInt32]]) {
        // Remove engines for targets no longer active OR whose audio object IDs changed
        for (targetID, engine) in Array(engines) where activeTargets[targetID] != engine.audioObjectIDs {
            engines.removeValue(forKey: targetID)
            stopOffMain(engine)
        }

        // Cancel in-flight builds for targets no longer active
        for targetID in Array(buildTokens.keys) where activeTargets[targetID] == nil {
            buildTokens.removeValue(forKey: targetID)
            pendingRequests.removeValue(forKey: targetID)
        }

        // A1: For still-active targets whose IDs changed and have an in-flight build,
        // the token invalidation above will cause the build completion to discard the renderer.
        // We must also clear any stale pendingRequests and re-queue with the current IDs.
        // The build completion will see buildTokens[targetID] != token and discard the renderer,
        // then nothing restarts it. We need to cancel the stale token and start a fresh build.
        for (targetID, currentIDs) in activeTargets {
            guard buildTokens[targetID] != nil else { continue }
            // There is an in-flight build. Check if the IDs it was built for differ.
            // We stored the pending request to track what the latest desired state is.
            // If the pending request IDs differ from currentIDs, update it.
            if let pending = pendingRequests[targetID], pending.audioObjectIDs != currentIDs {
                // Update pending to use the latest IDs from reconcile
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

    private func isPassthrough(_ volume: Double) -> Bool {
        abs(volume - 1) < Self.passthroughThreshold
    }

    static func clamp(_ volume: Double) -> Double {
        guard volume.isFinite else { return 1 }
        return min(max(volume, 0), maxVolume)
    }
}

private struct VolumeRequest {
    let volume: Double
    let audioObjectIDs: [UInt32]
}
