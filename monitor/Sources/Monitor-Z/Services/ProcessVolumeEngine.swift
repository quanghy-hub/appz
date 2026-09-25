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
    private let queue = DispatchQueue(label: "com.elegracer.NetSpeedMonitor.process-volume", qos: .userInitiated)

    init() {}

    /// For testing: resets internal state
    func resetForTesting() {
        for engine in engines.values {
            stopOffMain(engine)
        }
        engines.removeAll()
        buildTokens.removeAll()
        pendingRequests.removeAll()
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
        queue.async { [weak self] in
            guard let renderer = ProcessGainRenderer(
                audioObjectIDs: audioObjectIDs,
                gain: Float(volume),
                maxGain: Float(Self.maxVolume)
            ) else {
                logger.warning("Process volume renderer could not start for \(targetID)")
                DispatchQueue.main.async {
                    if self?.buildTokens[targetID] == token {
                        self?.buildTokens.removeValue(forKey: targetID)
                        // Process any pending request that arrived during build failure
                        if let pending = self?.pendingRequests.removeValue(forKey: targetID) {
                            self?.apply(
                                volume: pending.volume,
                                targetID: targetID,
                                audioObjectIDs: pending.audioObjectIDs
                            )
                        }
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

    func reconcile(activeTargets: [String: [UInt32]]) {
        // Remove engines for targets no longer active
        for (targetID, engine) in Array(engines) where activeTargets[targetID] != engine.audioObjectIDs {
            engines.removeValue(forKey: targetID)
            buildTokens.removeValue(forKey: targetID)
            pendingRequests.removeValue(forKey: targetID)
            stopOffMain(engine)
        }
        // Cancel in-flight builds for targets no longer active
        for targetID in Array(buildTokens.keys) where activeTargets[targetID] == nil {
            buildTokens.removeValue(forKey: targetID)
            pendingRequests.removeValue(forKey: targetID)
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
