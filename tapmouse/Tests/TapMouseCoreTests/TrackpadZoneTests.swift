@testable import TapMouseCore
import XCTest

final class TrackpadZoneTests: XCTestCase {
    func testZoneTableFingerCountAndCoordinates() {
        let tuning = TrackpadTuningSettings.default

        // Multi-finger inputs should always resolve to nil
        XCTAssertNil(tuning.specialPositionKind(fingerCount: .two, x: 0.05, y: 0.8))
        XCTAssertNil(tuning.specialPositionKind(fingerCount: .three, x: 0.05, y: 0.8))
        XCTAssertNil(tuning.specialPositionKind(fingerCount: .four, x: 0.05, y: 0.8))

        // Center trackpad -> nil
        XCTAssertNil(tuning.specialPositionKind(fingerCount: .one, x: 0.5, y: 0.5))

        // Right edge -> nil (no special positions on right edge, keeps rightEdgeWidthPercent semantics)
        XCTAssertNil(tuning.specialPositionKind(fingerCount: .one, x: 0.95, y: 0.5))

        // Left edge top / bottom
        XCTAssertEqual(
            tuning.specialPositionKind(fingerCount: .one, x: 0.05, y: 0.8),
            .leftEdgeForceTop
        )
        XCTAssertEqual(
            tuning.specialPositionKind(fingerCount: .one, x: 0.05, y: 0.2),
            .leftEdgeForceBottom
        )

        // Top edge zones (y >= 0.90 with default 10% topEdgeHeightPercent)
        // Usable horizontal span is [0.10, 0.90]. Left third: < 0.366, middle: 0.366-0.633, right: >= 0.633
        XCTAssertEqual(
            tuning.specialPositionKind(fingerCount: .one, x: 0.25, y: 0.95),
            .topEdgeForceLeft
        )
        XCTAssertEqual(
            tuning.specialPositionKind(fingerCount: .one, x: 0.50, y: 0.95),
            .topEdgeForceCenterLeft
        )
        XCTAssertEqual(
            tuning.specialPositionKind(fingerCount: .one, x: 0.75, y: 0.95),
            .topEdgeForceRight
        )

        // Bottom edge zones (y <= 0.10 with default 10% bottomEdgeHeightPercent)
        XCTAssertEqual(
            tuning.specialPositionKind(fingerCount: .one, x: 0.25, y: 0.05),
            .bottomEdgeForceLeft
        )
        XCTAssertEqual(
            tuning.specialPositionKind(fingerCount: .one, x: 0.50, y: 0.05),
            .bottomEdgeForceCenterLeft
        )
        XCTAssertEqual(
            tuning.specialPositionKind(fingerCount: .one, x: 0.75, y: 0.05),
            .bottomEdgeForceRight
        )
    }
}
