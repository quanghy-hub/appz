import CoreGraphics
import TapMouseCore
import XCTest

// MARK: - CGEvent+Extensions tests

final class CGEventExtensionsTests: XCTestCase {
    // MARK: isDiscreteMouseWheelScroll

    func testIsDiscrete_allZeroPhases_returnsTrue() throws {
        let ev = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
            wheel1: 1, wheel2: 0, wheel3: 0
        ))
        ev.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
        ev.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
        ev.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
        XCTAssertTrue(ev.isDiscreteMouseWheelScroll, "phase=0, momentum=0, continuous=0 → discrete")
    }

    func testIsDiscrete_nonZeroScrollPhase_returnsFalse() throws {
        let ev = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
            wheel1: 1, wheel2: 0, wheel3: 0
        ))
        ev.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1)
        ev.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
        ev.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
        XCTAssertFalse(ev.isDiscreteMouseWheelScroll, "scrollPhase != 0 → không discrete")
    }

    func testIsDiscrete_continuous_returnsFalse() throws {
        let ev = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
            wheel1: 1, wheel2: 0, wheel3: 0
        ))
        ev.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
        ev.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
        ev.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        XCTAssertFalse(ev.isDiscreteMouseWheelScroll, "isContinuous=1 → không discrete")
    }

    // MARK: verticalScrollDirection

    func testVerticalScrollDirection_positiveDelta1_returnsUp() throws {
        let ev = try XCTUnwrap(makeDiscreteScroll(deltaY: 3))
        XCTAssertEqual(ev.verticalScrollDirection(), 1, "Positive delta → scroll up = +1")
    }

    func testVerticalScrollDirection_negativeDelta_returnsDown() throws {
        let ev = try XCTUnwrap(makeDiscreteScroll(deltaY: -2))
        XCTAssertEqual(ev.verticalScrollDirection(), -1, "Negative delta → scroll down = -1")
    }

    func testVerticalScrollDirection_zeroDelta_returnsZero() throws {
        let ev = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
            wheel1: 0, wheel2: 0, wheel3: 0
        ))
        ev.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
        ev.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
        ev.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
        XCTAssertEqual(ev.verticalScrollDirection(), 0, "delta=0 → direction = 0")
    }

    // MARK: reverseMouseWheelVerticalDirection

    func testReverseMouseWheelVerticalDirection_positiveBecomeNegative() throws {
        let ev = try XCTUnwrap(makeDiscreteScroll(deltaY: 2))
        let before = ev.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        ev.reverseMouseWheelVerticalDirection()
        let after = ev.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        // Direction phải đổi chiều
        if before != 0 {
            XCTAssertTrue(before > 0 ? after < 0 : after > 0, "Reverse phải đổi chiều delta")
        }
    }

    func testReverseMouseWheelVerticalDirection_idempotentTwice() throws {
        let ev = try XCTUnwrap(makeDiscreteScroll(deltaY: 3))
        let before = ev.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        ev.reverseMouseWheelVerticalDirection()
        ev.reverseMouseWheelVerticalDirection()
        let after = ev.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        // Hai lần reverse → back to original
        XCTAssertEqual(before, after, "Hai lần reverse phải trả về delta gốc")
    }

    // MARK: applyVerticalScrollSettings – lineSteps

    func testApplyScrollSettings_lineSteps_upward() throws {
        let ev = try XCTUnwrap(makeDiscreteScroll(deltaY: 1))
        var settings = MouseScrollSettings.default
        settings.verticalScrollMode = .lineSteps
        settings.verticalScrollLines = 3
        ev.applyVerticalScrollSettings(settings)
        XCTAssertEqual(ev.getIntegerValueField(.scrollWheelEventDeltaAxis1), 3, "lineSteps=3 → delta=3")
    }

    func testApplyScrollSettings_lineSteps_downward() throws {
        let ev = try XCTUnwrap(makeDiscreteScroll(deltaY: -1))
        var settings = MouseScrollSettings.default
        settings.verticalScrollMode = .lineSteps
        settings.verticalScrollLines = 2
        ev.applyVerticalScrollSettings(settings)
        XCTAssertEqual(ev.getIntegerValueField(.scrollWheelEventDeltaAxis1), -2, "lineSteps=2 downward → delta=-2")
    }

    func testApplyScrollSettings_macOSAccelerated_noChange() throws {
        let ev = try XCTUnwrap(makeDiscreteScroll(deltaY: 2))
        let before = ev.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        var settings = MouseScrollSettings.default
        settings.verticalScrollMode = .macOSAccelerated
        ev.applyVerticalScrollSettings(settings)
        XCTAssertEqual(ev.getIntegerValueField(.scrollWheelEventDeltaAxis1), before, "macOSAccelerated không thay delta")
    }

    func testApplyScrollSettings_pixelSteps_setsContinuous() throws {
        let ev = try XCTUnwrap(makeDiscreteScroll(deltaY: 1))
        var settings = MouseScrollSettings.default
        settings.verticalScrollMode = .pixelSteps
        settings.verticalScrollPixels = 10
        ev.applyVerticalScrollSettings(settings)
        XCTAssertEqual(ev.getIntegerValueField(.scrollWheelEventIsContinuous), 1, "pixelSteps phải set isContinuous=1")
    }
}

// MARK: - MappingEvent+CGEvent tests

final class MappingEventCGEventTests: XCTestCase {
    // MARK: MappingEvent init from CGEvent types

    func testMappingEventInit_leftMouseDown() throws {
        let ev = try XCTUnwrap(makeMouseDown(.leftMouseDown))
        let mapped = MappingEvent(cgEventType: .leftMouseDown, event: ev)
        XCTAssertEqual(mapped, .buttonDown(.left), "leftMouseDown → .buttonDown(.left)")
    }

    func testMappingEventInit_leftMouseUp() throws {
        let ev = try XCTUnwrap(makeMouseUp(.leftMouseUp))
        let mapped = MappingEvent(cgEventType: .leftMouseUp, event: ev)
        XCTAssertEqual(mapped, .buttonUp(.left))
    }

    func testMappingEventInit_rightMouseDown() throws {
        let ev = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        let mapped = MappingEvent(cgEventType: .rightMouseDown, event: ev)
        XCTAssertEqual(mapped, .buttonDown(.right))
    }

    func testMappingEventInit_rightMouseUp() throws {
        let ev = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        let mapped = MappingEvent(cgEventType: .rightMouseUp, event: ev)
        XCTAssertEqual(mapped, .buttonUp(.right))
    }

    func testMappingEventInit_otherMouseDown_middleButton() throws {
        let ev = try XCTUnwrap(makeMouseDown(.otherMouseDown, buttonNum: 2)) // middle = 2
        let mapped = MappingEvent(cgEventType: .otherMouseDown, event: ev)
        XCTAssertEqual(mapped, .buttonDown(.middle))
    }

    func testMappingEventInit_otherMouseUp_button3() throws {
        let ev = try XCTUnwrap(makeMouseUp(.otherMouseUp, buttonNum: 3))
        let mapped = MappingEvent(cgEventType: .otherMouseUp, event: ev)
        XCTAssertEqual(mapped, .buttonUp(.button3))
    }

    func testMappingEventInit_scrollUp() throws {
        let ev = try XCTUnwrap(makeDiscreteScroll(deltaY: 1))
        let mapped = MappingEvent(cgEventType: .scrollWheel, event: ev)
        XCTAssertEqual(mapped, .scroll(.up), "positive delta → .scroll(.up)")
    }

    func testMappingEventInit_scrollDown() throws {
        let ev = try XCTUnwrap(makeDiscreteScroll(deltaY: -1))
        let mapped = MappingEvent(cgEventType: .scrollWheel, event: ev)
        XCTAssertEqual(mapped, .scroll(.down), "negative delta → .scroll(.down)")
    }

    func testMappingEventInit_scrollZero_returnsNil() throws {
        let ev = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
            wheel1: 0, wheel2: 0, wheel3: 0
        ))
        ev.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
        ev.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
        ev.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
        let mapped = MappingEvent(cgEventType: .scrollWheel, event: ev)
        XCTAssertNil(mapped, "delta=0 scroll → MappingEvent phải nil")
    }

    func testMappingEventInit_unknownType_returnsNil() throws {
        let ev = try XCTUnwrap(makeMouseDown(.leftMouseDown))
        let mapped = MappingEvent(cgEventType: .null, event: ev)
        XCTAssertNil(mapped, "type=null → MappingEvent phải nil")
    }

    // MARK: PressEvent init

    func testPressEventInit_leftMouseDown_phaseIsDown() throws {
        let ev = try XCTUnwrap(makeMouseDown(.leftMouseDown))
        let press = PressEvent(type: .leftMouseDown, event: ev)
        XCTAssertNotNil(press)
        XCTAssertEqual(press?.button, .left)
        XCTAssertEqual(press?.phase, .down)
    }

    func testPressEventInit_rightMouseUp_phaseIsUp() throws {
        let ev = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        let press = PressEvent(type: .rightMouseUp, event: ev)
        XCTAssertEqual(press?.phase, .up)
        XCTAssertEqual(press?.button, .right)
    }

    func testPressEventInit_otherMouseDragged_phaseIsDragged() throws {
        let ev = try XCTUnwrap(makeMouseDrag(.otherMouseDragged, at: .zero, buttonNum: 2))
        let press = PressEvent(type: .otherMouseDragged, event: ev)
        XCTAssertEqual(press?.phase, .dragged)
        XCTAssertEqual(press?.button, .middle)
    }

    func testPressEventInit_scrollWheel_returnsNil() throws {
        let ev = try XCTUnwrap(makeDiscreteScroll(deltaY: 1))
        let press = PressEvent(type: .scrollWheel, event: ev)
        XCTAssertNil(press, "scrollWheel → PressEvent phải nil")
    }
}
