import CoreGraphics
import TapMouseCore
import XCTest

// MARK: - Additional CGEvent+Extensions coverage (pixelSteps, verticalScrollDirection fallbacks)

final class CGEventScrollAdvancedTests: XCTestCase {
    // MARK: applyVerticalScrollSettings – pixelSteps upward

    func testApplyScrollSettings_pixelSteps_upward() throws {
        let ev = try XCTUnwrap(makeDiscreteScroll(deltaY: 1))
        var settings = MouseScrollSettings.default
        settings.verticalScrollMode = .pixelSteps
        settings.verticalScrollPixels = 20
        ev.applyVerticalScrollSettings(settings)

        // isContinuous phải = 1 cho pixelSteps
        XCTAssertEqual(
            ev.getIntegerValueField(.scrollWheelEventIsContinuous), 1,
            "pixelSteps phải set isContinuous=1"
        )
        // pointDelta phải dương (upward scroll)
        let pointDelta = ev.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        XCTAssertGreaterThan(pointDelta, 0, "pixelSteps upward: pointDelta phải dương")
    }

    func testApplyScrollSettings_pixelSteps_downward() throws {
        let ev = try XCTUnwrap(makeDiscreteScroll(deltaY: -1))
        var settings = MouseScrollSettings.default
        settings.verticalScrollMode = .pixelSteps
        settings.verticalScrollPixels = 15
        ev.applyVerticalScrollSettings(settings)

        let pointDelta = ev.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        XCTAssertLessThan(pointDelta, 0, "pixelSteps downward: pointDelta phải âm")
    }

    // MARK: verticalScrollDirection – zero integerDelta, nonzero pointDelta

    func testVerticalScrollDirection_zeroIntegerDeltaPositivePointDelta_returnsUp() throws {
        let ev = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel,
            wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0
        ))
        // Clear integer delta
        ev.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 0)
        // Set positive pointDelta
        ev.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: 5.0)
        ev.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0)

        XCTAssertEqual(ev.verticalScrollDirection(), 1, "pointDelta>0 với integerDelta=0 → up (+1)")
    }

    func testVerticalScrollDirection_zeroIntegerDeltaNegativePointDelta_returnsDown() throws {
        let ev = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel,
            wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0
        ))
        ev.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 0)
        ev.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: -3.0)
        ev.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0)

        XCTAssertEqual(ev.verticalScrollDirection(), -1, "pointDelta<0 với integerDelta=0 → down (-1)")
    }

    func testVerticalScrollDirection_zeroPointDeltaPositiveFixedDelta_returnsUp() throws {
        let ev = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel,
            wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0
        ))
        ev.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 0)
        ev.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: 0)
        ev.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 2.5)

        XCTAssertEqual(ev.verticalScrollDirection(), 1, "fixedDelta>0 phải trả về up (+1)")
    }

    // MARK: reverseMouseWheelVerticalDirection – fixedDelta and pointDelta reversed

    func testReverseMouseWheelVerticalDirection_reversesAllFields() throws {
        let ev = try XCTUnwrap(makeDiscreteScroll(deltaY: 2))
        // Set all delta fields explicitly
        ev.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 2.0)
        ev.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: 2.0)

        let beforeFixed = ev.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let beforePoint = ev.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        let beforeInt = ev.getIntegerValueField(.scrollWheelEventDeltaAxis1)

        ev.reverseMouseWheelVerticalDirection()

        let afterFixed = ev.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let afterPoint = ev.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        let afterInt = ev.getIntegerValueField(.scrollWheelEventDeltaAxis1)

        if beforeFixed != 0 {
            XCTAssertEqual(afterFixed, -beforeFixed, "fixedDelta phải đảo chiều")
        }
        if beforePoint != 0 {
            XCTAssertEqual(afterPoint, -beforePoint, "pointDelta phải đảo chiều")
        }
        if beforeInt != 0 {
            XCTAssertTrue(
                (beforeInt > 0 && afterInt < 0) || (beforeInt < 0 && afterInt > 0),
                "integerDelta phải đảo chiều"
            )
        }
    }

    // MARK: applyVerticalScrollSettings – direction=0 path (no change)

    func testApplyScrollSettings_zeroDirection_noChange() throws {
        // delta=0 on all axes → direction=0 → applyVerticalScrollSettings returns early
        let ev = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .line,
            wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0
        ))
        ev.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 0)
        ev.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: 0)
        ev.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0)

        var settings = MouseScrollSettings.default
        settings.verticalScrollMode = .lineSteps
        settings.verticalScrollLines = 5

        ev.applyVerticalScrollSettings(settings)

        // delta must remain 0 (direction==0 early return)
        XCTAssertEqual(ev.getIntegerValueField(.scrollWheelEventDeltaAxis1), 0, "direction=0: delta phải không thay đổi")
    }
}
