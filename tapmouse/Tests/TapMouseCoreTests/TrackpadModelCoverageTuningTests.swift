import Foundation
@testable import TapMouseCore
import XCTest

final class TrackpadModelCoverageTuningTests: XCTestCase {
    func testClampingAndComputedProperties() throws {
        let low = TrackpadTuningSettings(
            tapTimeoutMS: 0,
            holdDurationMS: 0,
            touchEndDebounceMS: 0,
            tapMovementThresholdPermille: 0,
            rawSwipeDistancePermille: 0,
            perFingerSwipeDistancePermille: 0,
            rawSwipeAxisDominancePercent: 0,
            rawSwipeOneShotWindowMS: 0,
            doubleTapWindowMS: 0,
            leftForceEdgeWidthPercent: 0,
            rightEdgeWidthPercent: 0,
            topEdgeHeightPercent: 0,
            bottomEdgeHeightPercent: 0
        )
        XCTAssertEqual(low.tapTimeoutMS, 180)
        XCTAssertEqual(low.holdDurationMS, 250)
        XCTAssertEqual(low.touchEndDebounceMS, 20)
        XCTAssertEqual(low.tapMovementThresholdPermille, 20)
        XCTAssertEqual(low.rawSwipeDistancePermille, 20)
        XCTAssertEqual(low.perFingerSwipeDistancePermille, 10)
        XCTAssertEqual(low.rawSwipeAxisDominancePercent, 100)
        XCTAssertEqual(low.rawSwipeOneShotWindowMS, 80)
        XCTAssertEqual(low.doubleTapWindowMS, 160)
        XCTAssertEqual(low.leftForceEdgeWidthPercent, 5)
        XCTAssertEqual(low.rightEdgeWidthPercent, 5)
        XCTAssertEqual(low.topEdgeHeightPercent, 5)
        XCTAssertEqual(low.bottomEdgeHeightPercent, 5)

        let def = TrackpadTuningSettings.default
        XCTAssertEqual(def.tapTimeout, Double(def.tapTimeoutMS) / 1000.0)
        XCTAssertEqual(def.holdDuration, Double(def.holdDurationMS) / 1000.0)
        XCTAssertEqual(def.touchEndDebounceMilliseconds, def.touchEndDebounceMS)
        XCTAssertEqual(def.tapMovementThreshold, Double(def.tapMovementThresholdPermille) / 1000.0)
        XCTAssertEqual(def.rawSwipeDistanceThreshold, Double(def.rawSwipeDistancePermille) / 1000.0)
        XCTAssertEqual(def.perFingerSwipeDistanceThreshold, Double(def.perFingerSwipeDistancePermille) / 1000.0)
        XCTAssertEqual(def.rawSwipeAxisDominanceRatio, Double(def.rawSwipeAxisDominancePercent) / 100.0)
        XCTAssertEqual(def.rawSwipeOneShotWindow, Double(def.rawSwipeOneShotWindowMS) / 1000.0)
        XCTAssertEqual(def.doubleTapWindow, Double(def.doubleTapWindowMS) / 1000.0)

        let highJSON = Data("{ \"tapTimeoutMS\": 9999, \"holdDurationMS\": 9999 }".utf8)
        let high = try JSONDecoder().decode(TrackpadTuningSettings.self, from: highJSON)
        XCTAssertEqual(high.tapTimeoutMS, 800)
        XCTAssertEqual(high.holdDurationMS, 1500)
    }

    func testSpecialPositionKindDetection() {
        let tuning = TrackpadTuningSettings.default

        XCTAssertNil(tuning.specialPositionKind(fingerCount: .two, x: 0.05, y: 0.5))

        // Left edge vertical zones
        XCTAssertEqual(tuning.specialPositionKind(fingerCount: .one, x: 0.05, y: 0.7), .leftEdgeForceTop)
        XCTAssertEqual(tuning.specialPositionKind(fingerCount: .one, x: 0.05, y: 0.2), .leftEdgeForceBottom)

        // Top edge zones (x outside left edge, y near 1.0)
        XCTAssertEqual(tuning.specialPositionKind(fingerCount: .one, x: 0.2, y: 0.95), .topEdgeForceLeft)
        XCTAssertEqual(tuning.specialPositionKind(fingerCount: .one, x: 0.5, y: 0.95), .topEdgeForceCenterLeft)
        XCTAssertEqual(tuning.specialPositionKind(fingerCount: .one, x: 0.8, y: 0.95), .topEdgeForceRight)

        // Bottom edge zones (x outside left edge, y near 0.0)
        XCTAssertEqual(tuning.specialPositionKind(fingerCount: .one, x: 0.2, y: 0.05), .bottomEdgeForceLeft)
        XCTAssertEqual(tuning.specialPositionKind(fingerCount: .one, x: 0.5, y: 0.05), .bottomEdgeForceCenterLeft)
        XCTAssertEqual(tuning.specialPositionKind(fingerCount: .one, x: 0.8, y: 0.05), .bottomEdgeForceRight)

        // Middle zone (neither left edge nor top nor bottom)
        XCTAssertNil(tuning.specialPositionKind(fingerCount: .one, x: 0.5, y: 0.5))

        // Overlapping unusable edges condition
        var wideTuning = TrackpadTuningSettings()
        wideTuning.leftForceEdgeWidthPercent = 30
        wideTuning.rightEdgeWidthPercent = 30
        // usableLeft = 0.3, usableRight = 0.7, usableRight > usableLeft is true.
        // What if we test x clamped out-of-bounds:
        XCTAssertNotNil(wideTuning.specialPositionKind(fingerCount: .one, x: -1.0, y: -1.0))
        XCTAssertNotNil(wideTuning.specialPositionKind(fingerCount: .one, x: 2.0, y: 2.0))
    }
}
