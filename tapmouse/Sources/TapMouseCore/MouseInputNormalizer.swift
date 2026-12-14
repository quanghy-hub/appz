import Foundation

public struct MouseInputLocation: Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public enum MouseInputPhase: Equatable, Sendable {
    case down
    case up
}

public struct MouseInputSample: Equatable, Sendable {
    public let button: MouseButton
    public let phase: MouseInputPhase
    public let timestamp: TimeInterval
    public let location: MouseInputLocation

    public init(
        button: MouseButton,
        phase: MouseInputPhase,
        timestamp: TimeInterval,
        location: MouseInputLocation
    ) {
        self.button = button
        self.phase = phase
        self.timestamp = timestamp
        self.location = location
    }
}

public struct MouseInputNormalizerConfiguration: Equatable, Sendable {
    public let releaseGracePeriod: TimeInterval
    public let maximumBouncePressDuration: TimeInterval
    public let maximumBounceDistance: Double

    public init(
        releaseGracePeriod: TimeInterval = TapMouseConstants.bounceGracePeriod,
        maximumBouncePressDuration: TimeInterval = 0.06,
        maximumBounceDistance: Double = TapMouseConstants.maximumBounceDistance
    ) {
        self.releaseGracePeriod = releaseGracePeriod
        self.maximumBouncePressDuration = maximumBouncePressDuration
        self.maximumBounceDistance = maximumBounceDistance
    }
}

public enum MouseInputNormalizationOutcome: Equatable, Sendable {
    case deliver(MouseInputSample)
    case delayRelease(MouseButton, TimeInterval)
    case deliverThenDeliver(MouseInputSample, MouseInputSample)
    case suppress
}

public struct MouseInputNormalizer: Sendable {
    private struct PendingRelease: Sendable {
        let down: MouseInputSample
        let up: MouseInputSample
    }

    /// Cấu hình đang dùng. Thay đổi qua `updateConfiguration(_:)` (giữ nguyên state đang theo dõi)
    /// để filter bounce phản ánh settings thay vì hằng số nằm cứng trong code.
    public private(set) var configuration: MouseInputNormalizerConfiguration
    private var activeDowns: [MouseButton: MouseInputSample] = [:]
    private var pendingReleases: [MouseButton: PendingRelease] = [:]

    public init(configuration: MouseInputNormalizerConfiguration = .init()) {
        self.configuration = configuration
    }

    /// Cập nhật ngưỡng bounce từ settings. State (DOWN/UP đang chờ) được giữ nguyên.
    public mutating func updateConfiguration(_ configuration: MouseInputNormalizerConfiguration) {
        self.configuration = configuration
    }

    public mutating func handle(_ sample: MouseInputSample) -> MouseInputNormalizationOutcome {
        switch sample.phase {
        case .down:
            handleDown(sample)
        case .up:
            handleUp(sample)
        }
    }

    public mutating func releasePending(for button: MouseButton) -> MouseInputSample? {
        guard let pendingRelease = pendingReleases.removeValue(forKey: button) else {
            return nil
        }
        activeDowns[button] = nil
        return pendingRelease.up
    }

    public mutating func reset() {
        activeDowns.removeAll()
        pendingReleases.removeAll()
    }

    private mutating func handleDown(_ sample: MouseInputSample) -> MouseInputNormalizationOutcome {
        guard let pendingRelease = pendingReleases.removeValue(forKey: sample.button) else {
            activeDowns[sample.button] = sample
            return .deliver(sample)
        }

        if isBounceResume(pendingRelease, nextDown: sample) {
            return .suppress
        }

        activeDowns[sample.button] = sample
        return .deliverThenDeliver(pendingRelease.up, sample)
    }

    private mutating func handleUp(_ sample: MouseInputSample) -> MouseInputNormalizationOutcome {
        guard let down = activeDowns[sample.button] else {
            return .deliver(sample)
        }

        pendingReleases[sample.button] = PendingRelease(down: down, up: sample)
        return .delayRelease(sample.button, configuration.releaseGracePeriod)
    }

    private func isBounceResume(_ pendingRelease: PendingRelease, nextDown: MouseInputSample) -> Bool {
        // 0 ở ngưỡng thời gian hoặc khoảng cách = tắt hẳn filter (STATE_MACHINE.md: "0 = tắt filter").
        guard configuration.maximumBouncePressDuration > 0,
              configuration.maximumBounceDistance > 0
        else {
            return false
        }

        let pressDuration = pendingRelease.up.timestamp - pendingRelease.down.timestamp
        let resumeDelay = nextDown.timestamp - pendingRelease.up.timestamp
        guard pressDuration >= 0,
              resumeDelay >= 0,
              pressDuration <= configuration.maximumBouncePressDuration,
              resumeDelay <= configuration.releaseGracePeriod
        else {
            return false
        }

        let xDelta = pendingRelease.up.location.x - nextDown.location.x
        let yDelta = pendingRelease.up.location.y - nextDown.location.y
        // #19: single Core bounce gate (also used by session/recognizer).
        return PressGestureExclusion.isBounceDown(
            sinceLastUp: resumeDelay,
            distance: hypot(xDelta, yDelta),
            minimumDoubleClickInterval: configuration.releaseGracePeriod,
            maximumBounceDistance: configuration.maximumBounceDistance
        )
    }
}
