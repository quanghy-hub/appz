import CoreGraphics
import TapMouseCore
import XCTest

// MARK: - Scroll event tests

/// Tests cho scroll events: discrete vs continuous, invert direction, hold-combo arming.
final class EventTapScrollTests: XCTestCase {
    // MARK: Discrete scroll: invertWheelDirection

    func testScrollInvertVerticalDirection_upBecomesDown() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        var scrollSettings = MouseScrollSettings.default
        scrollSettings.invertWheelDirection = true
        let ctrl = makeController(scrollSettings: scrollSettings, sessionScheduler: scheduler, poster: poster)

        let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: 3)) // positive = scroll up
        let originalDelta = scroll.getIntegerValueField(.scrollWheelEventDeltaAxis1)

        ctrl.handleForTesting(type: .scrollWheel, event: scroll)

        // Sau khi invert, delta phải đảo chiều
        let newDelta = scroll.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        XCTAssertNotEqual(newDelta, 0, "Delta không được là 0 sau invert")
        if originalDelta != 0 {
            XCTAssertTrue(newDelta < 0, "Invert: scroll up (positive delta) phải thành negative")
        }
    }

    func testScrollNotInverted_deltaUnchanged() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        var scrollSettings = MouseScrollSettings.default
        scrollSettings.invertWheelDirection = false
        let ctrl = makeController(scrollSettings: scrollSettings, sessionScheduler: scheduler, poster: poster)

        let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: 3))
        let originalDelta = scroll.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        ctrl.handleForTesting(type: .scrollWheel, event: scroll)
        let newDelta = scroll.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        XCTAssertEqual(originalDelta, newDelta, "Không invert: delta phải giữ nguyên")
    }

    func testScrollLineStepsMode_deltaSetToConfiguredLines() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        var scrollSettings = MouseScrollSettings.default
        scrollSettings.verticalScrollMode = .lineSteps
        scrollSettings.verticalScrollLines = 5
        let ctrl = makeController(scrollSettings: scrollSettings, sessionScheduler: scheduler, poster: poster)

        let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: 1)) // direction = up (+1)
        ctrl.handleForTesting(type: .scrollWheel, event: scroll)

        let delta = scroll.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        XCTAssertEqual(delta, 5, "lineSteps mode: delta phải là số dòng được cài (5)")
    }

    // MARK: Scroll pass-through when no hold-combo

    func testScroll_passesThroughWithNoHoldCombo() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        // Không bật hold-combo
        let holdSettings = makeHoldSettings(button: .right, enabled: false)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: 2))
        let consumed = ctrl.handleForTesting(type: .scrollWheel, event: scroll)
        XCTAssertFalse(consumed, "Scroll phải pass through khi không có hold-combo")
    }

    // MARK: Continuous scroll (not discrete) passes through without modification

    func testContinuousScroll_notModifiedByDiscreteScrollLogic() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        var scrollSettings = MouseScrollSettings.default
        scrollSettings.verticalScrollMode = .lineSteps
        scrollSettings.verticalScrollLines = 10
        let ctrl = makeController(scrollSettings: scrollSettings, sessionScheduler: scheduler, poster: poster)

        // Tạo continuous scroll (scrollPhase != 0)
        let contScroll = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 1,
            wheel1: 1,
            wheel2: 0,
            wheel3: 0
        )
        contScroll?.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1) // phase != 0 → continuous
        let scroll = try XCTUnwrap(contScroll)

        ctrl.handleForTesting(type: .scrollWheel, event: scroll)

        // Delta không bị đổi thành 10 (vì continuous, không qua applyVerticalScrollSettings)
        let delta = scroll.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        XCTAssertNotEqual(delta, 10, "Continuous scroll không được thay delta theo lineSteps")
    }

    // MARK: I12: scroll event cũng phải pass PressLedger check

    func testScroll_zeroDirectionScrollDropped() throws {
        // Scroll với delta = 0 trên tất cả axes → MappingEvent init trả nil → event pass through
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeController(sessionScheduler: scheduler, poster: poster)

        let zeroScroll = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .line,
            wheelCount: 1,
            wheel1: 0,
            wheel2: 0,
            wheel3: 0
        )
        let scroll = try XCTUnwrap(zeroScroll)
        // Discrete marker
        scroll.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
        scroll.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
        scroll.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)

        let consumed = ctrl.handleForTesting(type: .scrollWheel, event: scroll)
        // delta=0 → MappingEvent init returns nil → event pass through (not consumed)
        XCTAssertFalse(consumed, "Scroll với delta=0 phải pass through (MappingEvent không tạo được)")
    }
}
