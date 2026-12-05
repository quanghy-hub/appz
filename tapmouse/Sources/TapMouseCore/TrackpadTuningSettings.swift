import Foundation

public struct TrackpadTuningSettings: Codable, Hashable, Sendable {
    public var tapTimeoutMS: Int
    public var holdDurationMS: Int
    public var touchEndDebounceMS: Int
    public var tapMovementThresholdPermille: Int
    public var rawSwipeDistancePermille: Int
    public var perFingerSwipeDistancePermille: Int
    public var rawSwipeAxisDominancePercent: Int
    public var rawSwipeOneShotWindowMS: Int
    public var doubleTapWindowMS: Int
    public var leftForceEdgeWidthPercent: Int
    public var rightEdgeWidthPercent: Int
    public var topEdgeHeightPercent: Int
    public var bottomEdgeHeightPercent: Int

    public init(
        tapTimeoutMS: Int = 420,
        holdDurationMS: Int = 450,
        touchEndDebounceMS: Int = 110,
        tapMovementThresholdPermille: Int = 75,
        rawSwipeDistancePermille: Int = 55,
        perFingerSwipeDistancePermille: Int = 28,
        rawSwipeAxisDominancePercent: Int = 120,
        rawSwipeOneShotWindowMS: Int = 280,
        doubleTapWindowMS: Int = 300,
        leftForceEdgeWidthPercent: Int = 10,
        rightEdgeWidthPercent: Int = 10,
        topEdgeHeightPercent: Int = 10,
        bottomEdgeHeightPercent: Int = 10
    ) {
        self.tapTimeoutMS = Self.clamped(tapTimeoutMS, min: 180, max: 800)
        self.holdDurationMS = Self.clamped(holdDurationMS, min: 250, max: 1500)
        self.touchEndDebounceMS = Self.clamped(touchEndDebounceMS, min: 20, max: 240)
        self.tapMovementThresholdPermille = Self.clamped(tapMovementThresholdPermille, min: 20, max: 140)
        self.rawSwipeDistancePermille = Self.clamped(rawSwipeDistancePermille, min: 20, max: 160)
        self.perFingerSwipeDistancePermille = Self.clamped(perFingerSwipeDistancePermille, min: 10, max: 120)
        self.rawSwipeAxisDominancePercent = Self.clamped(rawSwipeAxisDominancePercent, min: 100, max: 220)
        self.rawSwipeOneShotWindowMS = Self.clamped(rawSwipeOneShotWindowMS, min: 80, max: 1200)
        self.doubleTapWindowMS = Self.clamped(doubleTapWindowMS, min: 160, max: 700)
        self.leftForceEdgeWidthPercent = Self.clamped(leftForceEdgeWidthPercent, min: 5, max: 30)
        self.rightEdgeWidthPercent = Self.clamped(rightEdgeWidthPercent, min: 5, max: 30)
        self.topEdgeHeightPercent = Self.clamped(topEdgeHeightPercent, min: 5, max: 30)
        self.bottomEdgeHeightPercent = Self.clamped(bottomEdgeHeightPercent, min: 5, max: 30)
    }

    private enum CodingKeys: String, CodingKey {
        case tapTimeoutMS
        case holdDurationMS
        case touchEndDebounceMS
        case tapMovementThresholdPermille
        case rawSwipeDistancePermille
        case perFingerSwipeDistancePermille
        case rawSwipeAxisDominancePercent
        case rawSwipeOneShotWindowMS
        case doubleTapWindowMS
        case leftForceEdgeWidthPercent
        case rightEdgeWidthPercent
        case topEdgeHeightPercent
        case bottomEdgeHeightPercent
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Mọi trường decode "khoan dung": giá trị lạ chỉ làm trường đó về default.
        try self.init(
            tapTimeoutMS: container.decodeLossy(Int.self, forKey: .tapTimeoutMS, from: decoder, fallback: 420),
            holdDurationMS: container.decodeLossy(Int.self, forKey: .holdDurationMS, from: decoder, fallback: 450),
            touchEndDebounceMS: container.decodeLossy(Int.self, forKey: .touchEndDebounceMS, from: decoder, fallback: 110),
            tapMovementThresholdPermille: container.decodeLossy(Int.self, forKey: .tapMovementThresholdPermille, from: decoder, fallback: 75),
            rawSwipeDistancePermille: container.decodeLossy(Int.self, forKey: .rawSwipeDistancePermille, from: decoder, fallback: 55),
            perFingerSwipeDistancePermille: container.decodeLossy(Int.self, forKey: .perFingerSwipeDistancePermille, from: decoder, fallback: 28),
            rawSwipeAxisDominancePercent: container.decodeLossy(Int.self, forKey: .rawSwipeAxisDominancePercent, from: decoder, fallback: 120),
            rawSwipeOneShotWindowMS: container.decodeLossy(Int.self, forKey: .rawSwipeOneShotWindowMS, from: decoder, fallback: 280),
            doubleTapWindowMS: container.decodeLossy(Int.self, forKey: .doubleTapWindowMS, from: decoder, fallback: 300),
            leftForceEdgeWidthPercent: container.decodeLossy(Int.self, forKey: .leftForceEdgeWidthPercent, from: decoder, fallback: 10),
            rightEdgeWidthPercent: container.decodeLossy(Int.self, forKey: .rightEdgeWidthPercent, from: decoder, fallback: 10),
            topEdgeHeightPercent: container.decodeLossy(Int.self, forKey: .topEdgeHeightPercent, from: decoder, fallback: 10),
            bottomEdgeHeightPercent: container.decodeLossy(Int.self, forKey: .bottomEdgeHeightPercent, from: decoder, fallback: 10)
        )
    }

    public static var `default`: TrackpadTuningSettings {
        TrackpadTuningSettings()
    }

    public var tapTimeout: TimeInterval {
        Double(tapTimeoutMS) / 1000.0
    }

    public var holdDuration: TimeInterval {
        Double(holdDurationMS) / 1000.0
    }

    public var touchEndDebounceMilliseconds: Int {
        touchEndDebounceMS
    }

    public var tapMovementThreshold: Double {
        Double(tapMovementThresholdPermille) / 1000.0
    }

    public var rawSwipeDistanceThreshold: Double {
        Double(rawSwipeDistancePermille) / 1000.0
    }

    public var perFingerSwipeDistanceThreshold: Double {
        Double(perFingerSwipeDistancePermille) / 1000.0
    }

    public var rawSwipeAxisDominanceRatio: Double {
        Double(rawSwipeAxisDominancePercent) / 100.0
    }

    public var rawSwipeOneShotWindow: TimeInterval {
        Double(rawSwipeOneShotWindowMS) / 1000.0
    }

    public var doubleTapWindow: TimeInterval {
        Double(doubleTapWindowMS) / 1000.0
    }

    public func specialPositionKind(fingerCount: TrackpadFingerCount, x: Double, y: Double) -> TrackpadGestureKind? {
        guard fingerCount == .one else {
            return nil
        }

        let x = min(max(x, 0), 1)
        let y = min(max(y, 0), 1)
        let leftWidth = Double(leftForceEdgeWidthPercent) / 100.0
        let rightWidth = Double(rightEdgeWidthPercent) / 100.0
        let topHeight = Double(topEdgeHeightPercent) / 100.0
        let bottomHeight = Double(bottomEdgeHeightPercent) / 100.0

        if x <= leftWidth {
            return verticalSpecialPositionKind(fingerCount: fingerCount, y: y)
        }

        let usableLeft = leftWidth
        let usableRight = 1.0 - rightWidth
        guard usableRight > usableLeft else {
            return nil
        }

        let horizontalRatio = (x - usableLeft) / (usableRight - usableLeft)
        if y >= 1.0 - topHeight {
            return horizontalSpecialPositionKind(fingerCount: fingerCount, edge: .top, x: horizontalRatio)
        }
        if y <= bottomHeight {
            return horizontalSpecialPositionKind(fingerCount: fingerCount, edge: .bottom, x: horizontalRatio)
        }

        return nil
    }

    public static func clamped(_ value: Int, min: Int, max: Int) -> Int {
        Swift.min(Swift.max(value, min), max)
    }

    private enum HorizontalSpecialEdge {
        case top
        case bottom
    }

    private func verticalSpecialPositionKind(
        fingerCount: TrackpadFingerCount,
        y: Double
    ) -> TrackpadGestureKind? {
        guard fingerCount == .one else {
            return nil
        }
        return y >= 0.5 ? .leftEdgeForceTop : .leftEdgeForceBottom
    }

    private func horizontalSpecialPositionKind(
        fingerCount: TrackpadFingerCount,
        edge: HorizontalSpecialEdge,
        x: Double
    ) -> TrackpadGestureKind? {
        let zone = if x < 1.0 / 3.0 {
            0
        } else if x < 2.0 / 3.0 {
            1
        } else {
            2
        }

        switch (fingerCount, edge, zone) {
        case (.one, .top, 0): return .topEdgeForceLeft
        case (.one, .top, 1): return .topEdgeForceCenterLeft
        case (.one, .top, _): return .topEdgeForceRight
        case (.one, .bottom, 0): return .bottomEdgeForceLeft
        case (.one, .bottom, 1): return .bottomEdgeForceCenterLeft
        case (.one, .bottom, _): return .bottomEdgeForceRight
        default: return nil
        }
    }
}
