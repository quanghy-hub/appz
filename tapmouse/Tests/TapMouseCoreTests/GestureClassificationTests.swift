import TapMouseCore
import XCTest

// MARK: - GestureClassificationTests

//
// Test "golden" cho GestureClassification: ghi lại behavior của code cũ trên fixture frames,
// sau đó dùng để xác nhận refactor không thay đổi hành vi.

final class GestureClassificationTests: XCTestCase {
    // MARK: - Shared thresholds (mặc định từ TrackpadTuningSettings.default)

    private var defaultThresholds: SwipeThresholds {
        let tuning = TrackpadTuningSettings.default
        return SwipeThresholds(
            swipeDistance: tuning.rawSwipeDistanceThreshold,
            perFingerSwipeDistance: tuning.perFingerSwipeDistanceThreshold,
            axisDominanceRatio: tuning.rawSwipeAxisDominanceRatio
        )
    }

    // MARK: - isTap: clean tap

    func testCleanTapRecognized() {
        // Tap ngắn, không di chuyển.
        XCTAssertTrue(GestureClassification.isTap(
            duration: 0.1,
            tapTimeout: 0.42,
            movementExceededSlop: false,
            limits: TapMovementLimits(maxDisplacement: 0.01, movementThreshold: 0.075),
            gestureConsumed: false
        ))
    }

    // MARK: - isTap: just under timeout

    func testTapJustUnderTimeoutAccepted() {
        let timeout: TimeInterval = 0.42
        XCTAssertTrue(GestureClassification.isTap(
            duration: timeout - 0.001,
            tapTimeout: timeout,
            movementExceededSlop: false,
            limits: TapMovementLimits(maxDisplacement: 0.0, movementThreshold: 0.075),
            gestureConsumed: false
        ))
    }

    // MARK: - isTap: just over timeout

    func testTapJustOverTimeoutRejected() {
        let timeout: TimeInterval = 0.42
        XCTAssertFalse(GestureClassification.isTap(
            duration: timeout + 0.001,
            tapTimeout: timeout,
            movementExceededSlop: false,
            limits: TapMovementLimits(maxDisplacement: 0.0, movementThreshold: 0.075),
            gestureConsumed: false
        ))
    }

    // MARK: - isTap: gesture already consumed (swipe happened)

    func testTapRejectedWhenGestureConsumed() {
        XCTAssertFalse(GestureClassification.isTap(
            duration: 0.1,
            tapTimeout: 0.42,
            movementExceededSlop: false,
            limits: TapMovementLimits(maxDisplacement: 0.0, movementThreshold: 0.075),
            gestureConsumed: true
        ))
    }

    // MARK: - isTap: movement exceeded slop

    func testTapRejectedWhenMovementExceededSlop() {
        XCTAssertFalse(GestureClassification.isTap(
            duration: 0.1,
            tapTimeout: 0.42,
            movementExceededSlop: true,
            limits: TapMovementLimits(maxDisplacement: 0.1, movementThreshold: 0.075),
            gestureConsumed: false
        ))
    }

    // MARK: - isTap: displacement over threshold

    func testTapRejectedWhenDisplacementOverThreshold() {
        XCTAssertFalse(GestureClassification.isTap(
            duration: 0.1,
            tapTimeout: 0.42,
            movementExceededSlop: false,
            limits: TapMovementLimits(maxDisplacement: 0.08, movementThreshold: 0.075),
            gestureConsumed: false
        ))
    }

    // MARK: - swipeAxis

    func testSwipeAxisHorizontalWhenXDominates() {
        // x >> y: horizontal
        XCTAssertEqual(GestureClassification.swipeAxis(absX: 0.1, absY: 0.01, dominanceRatio: 1.2), .horizontal)
    }

    func testSwipeAxisVerticalWhenYDominates() {
        XCTAssertEqual(GestureClassification.swipeAxis(absX: 0.01, absY: 0.1, dominanceRatio: 1.2), .vertical)
    }

    func testSwipeAxisNilWhenDiagonal() {
        // Gần đường chéo 45°: không có trục dominant.
        XCTAssertNil(GestureClassification.swipeAxis(absX: 0.07, absY: 0.07, dominanceRatio: 1.2))
    }

    // MARK: - coherentSwipeDirection: 2-finger swipe

    /// 2 ngón swipe left
    func testTwoFingerSwipeLeft() {
        let deltas = [
            ContactDelta(dx: -0.1, dy: 0.005),
            ContactDelta(dx: -0.09, dy: -0.003)
        ]
        XCTAssertEqual(
            GestureClassification.coherentSwipeDirection(deltas: deltas, peakFingerCount: 2, thresholds: defaultThresholds),
            .left
        )
    }

    // MARK: - coherentSwipeDirection: 3-finger swipe in 4 directions

    func testThreeFingerSwipeRight() {
        let deltas = [
            ContactDelta(dx: 0.12, dy: 0.002),
            ContactDelta(dx: 0.11, dy: -0.001),
            ContactDelta(dx: 0.10, dy: 0.003)
        ]
        XCTAssertEqual(
            GestureClassification.coherentSwipeDirection(deltas: deltas, peakFingerCount: 3, thresholds: defaultThresholds),
            .right
        )
    }

    func testThreeFingerSwipeLeft() {
        let deltas = [
            ContactDelta(dx: -0.12, dy: 0.001),
            ContactDelta(dx: -0.11, dy: 0.002),
            ContactDelta(dx: -0.10, dy: -0.001)
        ]
        XCTAssertEqual(
            GestureClassification.coherentSwipeDirection(deltas: deltas, peakFingerCount: 3, thresholds: defaultThresholds),
            .left
        )
    }

    func testThreeFingerSwipeUp() {
        let deltas = [
            ContactDelta(dx: 0.001, dy: 0.12),
            ContactDelta(dx: -0.002, dy: 0.11),
            ContactDelta(dx: 0.003, dy: 0.10)
        ]
        XCTAssertEqual(
            GestureClassification.coherentSwipeDirection(deltas: deltas, peakFingerCount: 3, thresholds: defaultThresholds),
            .up
        )
    }

    func testThreeFingerSwipeDown() {
        let deltas = [
            ContactDelta(dx: -0.001, dy: -0.12),
            ContactDelta(dx: 0.001, dy: -0.11),
            ContactDelta(dx: 0.002, dy: -0.10)
        ]
        XCTAssertEqual(
            GestureClassification.coherentSwipeDirection(deltas: deltas, peakFingerCount: 3, thresholds: defaultThresholds),
            .down
        )
    }

    // MARK: - coherentSwipeDirection: 4-finger swipe

    func testFourFingerSwipeRight() {
        let deltas = [
            ContactDelta(dx: 0.13, dy: 0.001),
            ContactDelta(dx: 0.12, dy: -0.001),
            ContactDelta(dx: 0.11, dy: 0.002),
            ContactDelta(dx: 0.10, dy: -0.002)
        ]
        XCTAssertEqual(
            GestureClassification.coherentSwipeDirection(deltas: deltas, peakFingerCount: 4, thresholds: defaultThresholds),
            .right
        )
    }

    func testFourFingerSwipeDown() {
        let deltas = [
            ContactDelta(dx: 0.001, dy: -0.13),
            ContactDelta(dx: -0.001, dy: -0.12),
            ContactDelta(dx: 0.002, dy: -0.11),
            ContactDelta(dx: -0.002, dy: -0.10)
        ]
        XCTAssertEqual(
            GestureClassification.coherentSwipeDirection(deltas: deltas, peakFingerCount: 4, thresholds: defaultThresholds),
            .down
        )
    }

    // MARK: - coherentSwipeDirection: swipe with one lagging finger

    /// Cho phép 1 ngón thiếu delta (vừa chạm, chưa có baseline).
    /// peakFingerCount=3, chỉ 2 delta → vẫn nhận ra.
    func testThreeFingerSwipeWithOneLaggingFinger() {
        let deltas = [
            ContactDelta(dx: 0.12, dy: 0.001),
            ContactDelta(dx: 0.11, dy: -0.001)
            // ngón thứ 3 vừa chạm, không có delta
        ]
        XCTAssertEqual(
            GestureClassification.coherentSwipeDirection(deltas: deltas, peakFingerCount: 3, thresholds: defaultThresholds),
            .right
        )
    }

    /// peakFingerCount=4, chỉ 2 delta → NOT recognized (cần >= max(2, 4-1) = 3).
    func testFourFingerSwipeWithTwoLaggingFingersFails() {
        let deltas = [
            ContactDelta(dx: 0.12, dy: 0.001),
            ContactDelta(dx: 0.11, dy: -0.001)
        ]
        XCTAssertNil(
            GestureClassification.coherentSwipeDirection(deltas: deltas, peakFingerCount: 4, thresholds: defaultThresholds)
        )
    }

    // MARK: - coherentSwipeDirection: pinch-like divergent motion (NOT a swipe)

    /// Hai ngón di chuyển ngược chiều nhau (pinch-out) không phải swipe.
    func testPinchLikeDivergentMotionNotSwipe() {
        // Ngón 1 đi phải, ngón 2 đi trái → không đồng thuận.
        let deltas = [
            ContactDelta(dx: 0.1, dy: 0.001),
            ContactDelta(dx: -0.1, dy: -0.001)
        ]
        XCTAssertNil(
            GestureClassification.coherentSwipeDirection(deltas: deltas, peakFingerCount: 2, thresholds: defaultThresholds)
        )
    }

    /// 3 ngón: 2 đi phải, 1 đi trái mạnh → không đồng thuận theo perFinger check.
    func testThreeFingerDivergentNotSwipe() {
        let deltas = [
            ContactDelta(dx: 0.1, dy: 0.0),
            ContactDelta(dx: 0.1, dy: 0.0),
            ContactDelta(dx: -0.08, dy: 0.0) // ngón này đi ngược, vượt threshold ngược
        ]
        XCTAssertNil(
            GestureClassification.coherentSwipeDirection(deltas: deltas, peakFingerCount: 3, thresholds: defaultThresholds)
        )
    }

    // MARK: - coherentSwipeDirection: distance too small

    func testSwipeRejectedWhenDistanceTooSmall() {
        // delta nhỏ hơn swipeDistance threshold.
        let deltas = [
            ContactDelta(dx: 0.01, dy: 0.0),
            ContactDelta(dx: 0.01, dy: 0.0),
            ContactDelta(dx: 0.01, dy: 0.0)
        ]
        XCTAssertNil(
            GestureClassification.coherentSwipeDirection(deltas: deltas, peakFingerCount: 3, thresholds: defaultThresholds)
        )
    }

    // MARK: - coherentSwipeDirection: perFinger threshold not met

    /// Trung bình đủ lớn nhưng một ngón di chuyển quá ít → không nhận ra.
    func testSwipeRejectedWhenOneFingerMovedTooLittle() {
        let thresholds = defaultThresholds
        // perFingerSwipeDistanceThreshold = 0.028
        let deltas = [
            ContactDelta(dx: 0.1, dy: 0.0),
            ContactDelta(dx: 0.1, dy: 0.0),
            ContactDelta(dx: 0.01, dy: 0.0) // ngón này không đạt perFinger
        ]
        XCTAssertNil(
            GestureClassification.coherentSwipeDirection(deltas: deltas, peakFingerCount: 3, thresholds: thresholds)
        )
    }
}
