import TapMouseCore
import XCTest

// RawTouchTrackpadRecognizer va cac extension duoc bien dich truc tiep vao target.

// MARK: - Helpers

/// Tao mot RawTouchPoint don gian.
private func pt(id: Int32 = 0, x: CGFloat = 0.5, y: CGFloat = 0.5) -> RawTouchPoint {
    RawTouchPoint(id: id, position: CGPoint(x: x, y: y))
}

/// Tao RawTouchFrame.
private func mkFrame(contacts: [RawTouchPoint], ts: Double = 0) -> RawTouchFrame {
    RawTouchFrame(timestamp: ts, contacts: contacts)
}

/// Tuning voi debounce, tap-timeout va double-tap window kiem soat duoc.
private func testTuning(
    tapTimeoutMS: Int = 400,
    holdDurationMS: Int = 450,
    debounceMS: Int = 50,
    doubleTapWindowMS: Int = 300,
    swipePermille: Int = 55,
    perFingerPermille: Int = 28,
    dominancePercent: Int = 120
) -> TrackpadTuningSettings {
    TrackpadTuningSettings(
        tapTimeoutMS: tapTimeoutMS,
        holdDurationMS: holdDurationMS,
        touchEndDebounceMS: debounceMS,
        tapMovementThresholdPermille: 75,
        rawSwipeDistancePermille: swipePermille,
        perFingerSwipeDistancePermille: perFingerPermille,
        rawSwipeAxisDominancePercent: dominancePercent,
        rawSwipeOneShotWindowMS: 280,
        doubleTapWindowMS: doubleTapWindowMS
    )
}

// MARK: - RawTouchTrackpadRecognizerTests

@MainActor
final class RawTouchTrackpadRecognizerTests: XCTestCase {
    // Scheduler duoc tao moi cho moi test de co lap thoi gian.
    private var scheduler: ManualScheduler!
    private var gestures: [TrackpadGestureID] = []
    private var recognizer: RawTouchTrackpadRecognizer!

    override func setUp() async throws {
        try await super.setUp()
        scheduler = ManualScheduler()
        gestures = []
        recognizer = RawTouchTrackpadRecognizer(
            onGesture: { [weak self] gesture in self?.gestures.append(gesture) },
            scheduler: scheduler
        )
        recognizer.updateTuning(testTuning())
        // Dat state = running ma khong can private framework.
        RawTouchTrackpadRecognizer.activeRecognizer = recognizer
    }

    override func tearDown() async throws {
        RawTouchTrackpadRecognizer.activeRecognizer = nil
        try await super.tearDown()
    }

    // MARK: - Convenience

    // debounce = 50ms, double-tap window = 300ms
    // Advance qua debounce: 0.06s; advance qua double-tap window: 0.31s
    private let debounceAdvance: TimeInterval = 0.06
    private let doubleTapAdvance: TimeInterval = 0.31

    /// Mo phong touch: begin -> (optional mid frames) -> endFrame -> advance scheduler.
    /// fullAdvance = true: advance qua ca debounce + double-tap window (phat tap).
    /// fullAdvance = false: chi advance qua debounce (phat swipe/longpress da xay ra).
    private func touch(
        _ contacts: [RawTouchPoint],
        then more: [[RawTouchPoint]] = [],
        end: Bool = true,
        fullAdvance: Bool = true
    ) {
        recognizer.handle(mkFrame(contacts: contacts))
        for c in more {
            recognizer.handle(mkFrame(contacts: c))
        }
        if end {
            recognizer.endFrame()
        }
        if fullAdvance {
            scheduler.advance(by: debounceAdvance)
            scheduler.advance(by: doubleTapAdvance)
        }
    }

    // MARK: - 1-finger tap

    func testOneFingerTap_firesAfterScheduler() {
        touch([pt()])
        XCTAssertEqual(gestures.count, 1)
        XCTAssertEqual(gestures.first, TrackpadGestureID(fingerCount: .one, kind: .tap))
    }

    func testOneFingerTap_notFiredBeforeScheduler() {
        recognizer.handle(mkFrame(contacts: [pt()]))
        recognizer.endFrame()
        // Chua advance -> chua co gesture.
        XCTAssertTrue(gestures.isEmpty)
        // Advance qua debounce: finishGesture chay, nhung tap con cho double-tap window.
        scheduler.advance(by: debounceAdvance)
        XCTAssertTrue(gestures.isEmpty, "Con cho double-tap window")
        // Advance qua double-tap window: tap phai phat.
        scheduler.advance(by: doubleTapAdvance)
        XCTAssertEqual(gestures.count, 1)
    }

    // MARK: - 2-finger tap

    func testTwoFingerTap() {
        touch([pt(id: 0), pt(id: 1, x: 0.6)])
        XCTAssertEqual(gestures.count, 1)
        XCTAssertEqual(gestures.first, TrackpadGestureID(fingerCount: .two, kind: .tap))
    }

    // MARK: - 3-finger tap

    func testThreeFingerTap() {
        touch([pt(id: 0, x: 0.3), pt(id: 1, x: 0.5), pt(id: 2, x: 0.7)])
        XCTAssertEqual(gestures.count, 1)
        XCTAssertEqual(gestures.first, TrackpadGestureID(fingerCount: .three, kind: .tap))
    }

    // MARK: - Tap timeout: cham qua dai khong phai tap

    func testTapExceedingTimeout_isNotATap() {
        recognizer.handle(mkFrame(contacts: [pt()]))
        // Gia lap cham keo dai: dat ca touchBeganDate va movementBaselineDate 500ms ve truoc.
        // fireTapIfNeeded() tinh duration = touchEndDate.timeIntervalSince(movementBaselineDate).
        // touchEndDate = Date() (set trong endFrame), movementBaselineDate = Date() - 0.5 -> duration ~0.5.
        let longAgo = Date().addingTimeInterval(-0.5)
        recognizer.touchBeganDate = longAgo
        recognizer.movementBaselineDate = longAgo
        recognizer.endFrame()
        // Advance qua debounce + double-tap window.
        scheduler.advance(by: debounceAdvance)
        scheduler.advance(by: doubleTapAdvance)
        XCTAssertTrue(gestures.isEmpty, "Cham dai hon tapTimeout khong phai tap")
    }

    // MARK: - Debounce: touchEndDate duoc ghi truoc debounce sleep (regression)

    func testTouchEndDate_recordedBeforeDebounce() {
        recognizer.handle(mkFrame(contacts: [pt()]))
        recognizer.endFrame()
        // touchEndDate phai duoc ghi ngay trong endFrame(), truoc khi scheduler delay chay.
        XCTAssertNotNil(recognizer.touchEndDate, "touchEndDate phai duoc ghi trong endFrame()")
        // Advance qua debounce + double-tap window -> tap phat ra.
        scheduler.advance(by: debounceAdvance)
        scheduler.advance(by: doubleTapAdvance)
        XCTAssertEqual(gestures.count, 1, "Tap van phat ra sau debounce va double-tap window")
    }

    // MARK: - Movement -> khong phai tap

    func testMovementExceedsThreshold_notATap() {
        // Frame 1: thiet lap baseline (startPositions). Bat dau o trung tam (tranh edge triggers).
        // Frame 2: di chuyen 0.3 (> tapMovementThreshold 0.075) -> movementExceededTapSlop = true.
        // Dung y = 0.5 va tranh bien de khong koi edgeSwipe / specialPosition.
        recognizer.handle(mkFrame(contacts: [RawTouchPoint(id: 0, position: CGPoint(x: 0.4, y: 0.5))]))
        recognizer.handle(mkFrame(contacts: [RawTouchPoint(id: 0, position: CGPoint(x: 0.7, y: 0.5))]))
        recognizer.endFrame()
        scheduler.advance(by: debounceAdvance)
        scheduler.advance(by: doubleTapAdvance)
        // movementExceededTapSlop = true -> tap bi chặn. Nhung swipe 1 ngon (edgeSwipe) co the phat
        // neu x bat dau o edge. Test nay chi kiem tra khong co tap -> gesture co the la swipe.
        let tapGestures = gestures.filter { $0.kind == .tap }
        XCTAssertTrue(tapGestures.isEmpty, "Di chuyen qua nhieu khong phai tap")
    }

    // MARK: - gestureConsumed ngan double fire

    func testGestureConsumedPreventsTap() {
        recognizer.handle(mkFrame(contacts: [pt()]))
        recognizer.gestureConsumed = true
        recognizer.endFrame()
        scheduler.advance(by: debounceAdvance)
        scheduler.advance(by: doubleTapAdvance)
        XCTAssertTrue(gestures.isEmpty, "gestureConsumed phai ngan tap")
    }

    // MARK: - 3-finger swipe right

    func testThreeFingerSwipeRight() {
        let start = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.1, y: 0.5)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.2, y: 0.5)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.3, y: 0.5))
        ]
        // Dich phai 0.15 (> rawSwipeDistanceThreshold 0.055).
        let moved = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.25, y: 0.5)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.35, y: 0.5)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.45, y: 0.5))
        ]
        recognizer.handle(mkFrame(contacts: start))
        recognizer.handle(mkFrame(contacts: moved))
        XCTAssertEqual(gestures.count, 1)
        XCTAssertEqual(gestures.first, TrackpadGestureID(fingerCount: .three, kind: .swipeRight))
    }

    // MARK: - 3-finger swipe left

    func testThreeFingerSwipeLeft() {
        let start = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.6, y: 0.5)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.7, y: 0.5)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.8, y: 0.5))
        ]
        let moved = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.45, y: 0.5)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.55, y: 0.5)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.65, y: 0.5))
        ]
        recognizer.handle(mkFrame(contacts: start))
        recognizer.handle(mkFrame(contacts: moved))
        XCTAssertEqual(gestures.count, 1)
        XCTAssertEqual(gestures.first, TrackpadGestureID(fingerCount: .three, kind: .swipeLeft))
    }

    // MARK: - 3-finger swipe up

    func testThreeFingerSwipeUp() {
        let start = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.3, y: 0.3)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.5, y: 0.3)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.7, y: 0.3))
        ]
        let moved = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.3, y: 0.46)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.5, y: 0.46)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.7, y: 0.46))
        ]
        recognizer.handle(mkFrame(contacts: start))
        recognizer.handle(mkFrame(contacts: moved))
        XCTAssertEqual(gestures.count, 1)
        XCTAssertEqual(gestures.first, TrackpadGestureID(fingerCount: .three, kind: .swipeUp))
    }

    // MARK: - 3-finger swipe down

    func testThreeFingerSwipeDown() {
        let start = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.3, y: 0.7)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.5, y: 0.7)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.7, y: 0.7))
        ]
        let moved = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.3, y: 0.54)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.5, y: 0.54)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.7, y: 0.54))
        ]
        recognizer.handle(mkFrame(contacts: start))
        recognizer.handle(mkFrame(contacts: moved))
        XCTAssertEqual(gestures.count, 1)
        XCTAssertEqual(gestures.first, TrackpadGestureID(fingerCount: .three, kind: .swipeDown))
    }

    // MARK: - 4-finger swipe right

    func testFourFingerSwipeRight() {
        let start = (0 ..< 4).map { step in
            RawTouchPoint(id: Int32(step), position: CGPoint(x: CGFloat(step) * 0.1 + 0.1, y: 0.5))
        }
        let moved = (0 ..< 4).map { step in
            RawTouchPoint(id: Int32(step), position: CGPoint(x: CGFloat(step) * 0.1 + 0.26, y: 0.5))
        }
        recognizer.handle(mkFrame(contacts: start))
        recognizer.handle(mkFrame(contacts: moved))
        XCTAssertEqual(gestures.count, 1)
        XCTAssertEqual(gestures.first, TrackpadGestureID(fingerCount: .four, kind: .swipeRight))
    }

    // MARK: - Swipe voi mot ngon lag

    func testThreeFingerSwipe_oneLaggingFinger_stillRecognized() {
        // GestureClassification.coherentSwipeDirection cho phep toi da 1 ngon thieu delta.
        let start = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.2, y: 0.5)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.4, y: 0.5)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.6, y: 0.5))
        ]
        let moved = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.37, y: 0.5)), // dx = +0.17
            RawTouchPoint(id: 1, position: CGPoint(x: 0.57, y: 0.5)), // dx = +0.17
            RawTouchPoint(id: 2, position: CGPoint(x: 0.76, y: 0.5)) // dx = +0.16
        ]
        recognizer.handle(mkFrame(contacts: start))
        recognizer.handle(mkFrame(contacts: moved))
        XCTAssertEqual(gestures.count, 1)
        XCTAssertEqual(gestures.first?.kind, .swipeRight)
    }

    // MARK: - Pinch-like divergent motion khong phai swipe

    func testDivergentMotion_notASwipe() {
        let start = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.4, y: 0.5)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.5, y: 0.5)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.6, y: 0.5))
        ]
        // Ngan 0 di trai, ngan 2 di phai -> khong dong chieu -> khong phai swipe.
        let diverged = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.25, y: 0.5)), // dx = -0.15
            RawTouchPoint(id: 1, position: CGPoint(x: 0.5, y: 0.5)), // dx = 0
            RawTouchPoint(id: 2, position: CGPoint(x: 0.75, y: 0.5)) // dx = +0.15
        ]
        recognizer.handle(mkFrame(contacts: start))
        recognizer.handle(mkFrame(contacts: diverged))
        XCTAssertTrue(gestures.isEmpty, "Chuyen dong phan ky khong phai swipe")
    }

    // MARK: - 2-finger long press

    func testTwoFingerLongPress_firesAfterHoldDuration() {
        // De scheduleLongPressIfNeeded duoc goi, peakFingerCount phai tang giua cac frames.
        // Bat dau voi 1 ngon, sau do them ngon thu 2 -> peak tang 1->2 -> schedule long press.
        let oneFinger = [pt(id: 0)]
        let twoFingers = [pt(id: 0), pt(id: 1, x: 0.6)]
        recognizer.handle(mkFrame(contacts: oneFinger)) // peak = 1, khong schedule
        recognizer.handle(mkFrame(contacts: twoFingers)) // peak 1->2 -> scheduleLongPressIfNeeded()
        XCTAssertTrue(gestures.isEmpty, "Chua den holdDuration")
        // Advance qua holdDuration (450ms).
        scheduler.advance(by: 0.46)
        XCTAssertEqual(gestures.count, 1)
        XCTAssertEqual(gestures.first, TrackpadGestureID(fingerCount: .two, kind: .longPress))
    }

    func testTwoFingerLongPress_cancelledByMovement() {
        let oneFinger = [pt(id: 0)]
        let twoFingers = [pt(id: 0), pt(id: 1, x: 0.6)]
        recognizer.handle(mkFrame(contacts: oneFinger))
        recognizer.handle(mkFrame(contacts: twoFingers)) // schedule long press
        // Di chuyen nhieu hon tapMovementThreshold -> cancel long press task.
        let moved = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.8, y: 0.5)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.9, y: 0.6))
        ]
        recognizer.handle(mkFrame(contacts: moved))
        scheduler.advance(by: 0.5)
        XCTAssertTrue(gestures.isEmpty, "Long press bi cancel khi di chuyen qua nhieu")
    }

    // MARK: - gestureConsumed ngan double fire sau swipe

    func testSwipeThenNoAdditionalGestureOnEndFrame() {
        let start = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.1, y: 0.5)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.2, y: 0.5)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.3, y: 0.5))
        ]
        let moved = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.25, y: 0.5)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.35, y: 0.5)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.45, y: 0.5))
        ]
        recognizer.handle(mkFrame(contacts: start))
        recognizer.handle(mkFrame(contacts: moved))
        XCTAssertEqual(gestures.count, 1) // swipe da phat
        recognizer.endFrame()
        scheduler.advance(by: 0.4)
        // Phai van chi co 1 gesture.
        XCTAssertEqual(gestures.count, 1, "gestureConsumed phai ngan tap sau swipe")
    }

    // MARK: - 1-finger edge swipe tu right edge

    func testOneFingerEdgeSwipeLeft_fromRightEdge() {
        // Right edge: x >= 1 - rightEdgeWidthPercent/100 = 0.9; swipe left (dx < 0).
        let start = RawTouchPoint(id: 0, position: CGPoint(x: 0.95, y: 0.5))
        let moved = RawTouchPoint(id: 0, position: CGPoint(x: 0.82, y: 0.5)) // dx = -0.13
        recognizer.handle(mkFrame(contacts: [start]))
        recognizer.handle(mkFrame(contacts: [moved]))
        XCTAssertEqual(gestures.count, 1)
        XCTAssertEqual(gestures.first, TrackpadGestureID(fingerCount: .one, kind: .edgeSwipeLeft))
    }

    // MARK: - Special position swipe (1-finger tu left edge top)

    func testOneFingerSpecialPositionSwipe_leftEdgeTop() {
        // Left edge top: x <= 0.10, y >= 0.5 -> leftEdgeForceTop; swipe right (dx > 0).
        let start = RawTouchPoint(id: 0, position: CGPoint(x: 0.05, y: 0.75))
        let moved = RawTouchPoint(id: 0, position: CGPoint(x: 0.20, y: 0.75)) // dx = +0.15
        recognizer.handle(mkFrame(contacts: [start]))
        recognizer.handle(mkFrame(contacts: [moved]))
        XCTAssertEqual(gestures.count, 1)
        let gesture = gestures.first
        XCTAssertEqual(gesture?.fingerCount, .one)
        XCTAssertEqual(gesture?.kind, .leftEdgeForceTop)
        XCTAssertEqual(gesture?.edgeScope, .edgeSwipeRight)
    }

    // MARK: - Reset khi stop()

    func testStopResetsState() {
        recognizer.handle(mkFrame(contacts: [pt()]))
        recognizer.stop()
        XCTAssertEqual(recognizer.currentFingerCount, 0)
        XCTAssertEqual(RawTouchTrackpadRecognizer.activeFingerCount, 0)
        XCTAssertEqual(recognizer.state, .stopped)
    }

    // MARK: - activeFingerCount updated synchronously

    func testActiveFingerCount_updatedSynchronouslyInHandle() {
        recognizer.handle(mkFrame(contacts: [pt(id: 0), pt(id: 1, x: 0.6)]))
        XCTAssertEqual(recognizer.currentFingerCount, 2)
    }

    func testActiveFingerCount_zeroAfterEndFrame() {
        recognizer.handle(mkFrame(contacts: [pt()]))
        recognizer.endFrame()
        XCTAssertEqual(recognizer.currentFingerCount, 0)
    }

    // MARK: - recentlyRecognizedDirectSwipe

    func testRecentlyRecognizedDirectSwipe_true() {
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .swipeLeft)
        recognizer.lastDirectSwipeGesture = gesture
        recognizer.lastDirectSwipeDate = Date()
        XCTAssertTrue(recognizer.recentlyRecognizedDirectSwipe(gesture, within: 0.8))
    }

    func testRecentlyRecognizedDirectSwipe_wrongGesture() {
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .swipeLeft)
        let other = TrackpadGestureID(fingerCount: .three, kind: .swipeRight)
        recognizer.lastDirectSwipeGesture = gesture
        recognizer.lastDirectSwipeDate = Date()
        XCTAssertFalse(recognizer.recentlyRecognizedDirectSwipe(other, within: 0.8))
    }

    func testRecentlyRecognizedDirectSwipe_tooOld() {
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .swipeLeft)
        recognizer.lastDirectSwipeGesture = gesture
        recognizer.lastDirectSwipeDate = Date().addingTimeInterval(-1.0)
        XCTAssertFalse(recognizer.recentlyRecognizedDirectSwipe(gesture, within: 0.8))
    }

    // MARK: - Double tap: hai lan tap trong doubleTapWindow

    func testDoubleTap_twoTapsWithinWindow() {
        let fingers = [pt(id: 0), pt(id: 1, x: 0.6)]
        // Tap dau tien.
        recognizer.handle(mkFrame(contacts: fingers))
        recognizer.endFrame()
        scheduler.advance(by: debounceAdvance) // qua debounce -> handleTap -> set lastTapDates
        XCTAssertEqual(gestures.count, 0, "Cho double-tap window tap 1")

        // Tap thu hai trong window (< 300ms).
        recognizer.handle(mkFrame(contacts: fingers))
        recognizer.endFrame()
        scheduler.advance(by: debounceAdvance) // qua debounce -> handleTap -> phat double tap
        XCTAssertEqual(gestures.count, 1)
        XCTAssertEqual(gestures.first, TrackpadGestureID(fingerCount: .two, kind: .doubleTap))
    }

    // MARK: - peakFingerCount tracking

    func testPeakFingerCount_tracksMaxFingers() {
        let two = [pt(id: 0), pt(id: 1, x: 0.6)]
        let three = [pt(id: 0, x: 0.3), pt(id: 1, x: 0.5), pt(id: 2, x: 0.7)]
        recognizer.handle(mkFrame(contacts: two))
        recognizer.handle(mkFrame(contacts: three))
        XCTAssertEqual(recognizer.peakFingerCount, 3)
    }

    // MARK: - endFrame noop khi khong co ngon tay

    func testEndFrame_noop_whenNoFingers() {
        recognizer.endFrame()
        XCTAssertTrue(gestures.isEmpty)
        scheduler.advance(by: 1.0)
        XCTAssertTrue(gestures.isEmpty)
    }

    // MARK: - sequenceID tang sau moi gesture

    func testGestureSequenceID_incrementsAfterFinish() {
        let seq0 = recognizer.gestureSequenceID
        recognizer.handle(mkFrame(contacts: [pt()]))
        recognizer.endFrame()
        scheduler.advance(by: debounceAdvance)
        // finishGesture -> resetGesture -> gestureSequenceID tang.
        XCTAssertGreaterThan(recognizer.gestureSequenceID, seq0)
    }
}
