import CoreGraphics
import TapMouseCore
import XCTest

/// Kiểm tra CGEvent.verticalScrollDirection() và MappingEvent(cgEventType:event:) với
/// CGEvent scroll tổng hợp. Bao gồm line units, pixel units, và zero delta (item 6).
final class ScrollDirectionTests: XCTestCase {
    // MARK: - CGEvent.verticalScrollDirection()

    func testLineUnitPositiveScrollIsUp() throws {
        let event = try XCTUnwrap(
            CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 3, wheel2: 0, wheel3: 0)
        )
        XCTAssertEqual(event.verticalScrollDirection(), 1)
    }

    func testLineUnitNegativeScrollIsDown() throws {
        let event = try XCTUnwrap(
            CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -3, wheel2: 0, wheel3: 0)
        )
        XCTAssertEqual(event.verticalScrollDirection(), -1)
    }

    func testLineUnitZeroDeltaIsNeutral() throws {
        let event = try XCTUnwrap(
            CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0)
        )
        XCTAssertEqual(event.verticalScrollDirection(), 0)
    }

    func testPixelUnitPositiveScrollIsUp() throws {
        let event = try XCTUnwrap(
            CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 100, wheel2: 0, wheel3: 0)
        )
        XCTAssertEqual(event.verticalScrollDirection(), 1)
    }

    func testPixelUnitNegativeScrollIsDown() throws {
        let event = try XCTUnwrap(
            CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -100, wheel2: 0, wheel3: 0)
        )
        XCTAssertEqual(event.verticalScrollDirection(), -1)
    }

    func testPixelUnitZeroDeltaIsNeutral() throws {
        let event = try XCTUnwrap(
            CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0)
        )
        XCTAssertEqual(event.verticalScrollDirection(), 0)
    }

    // MARK: - MappingEvent(cgEventType:event:) gọi lại verticalScrollDirection() (không nhân bản cascade)

    func testMappingEventLineUnitUpScroll() throws {
        let event = try XCTUnwrap(
            CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 2, wheel2: 0, wheel3: 0)
        )
        let mappingEvent = MappingEvent(cgEventType: .scrollWheel, event: event)
        XCTAssertEqual(mappingEvent, .scroll(.up))
    }

    func testMappingEventLineUnitDownScroll() throws {
        let event = try XCTUnwrap(
            CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -2, wheel2: 0, wheel3: 0)
        )
        let mappingEvent = MappingEvent(cgEventType: .scrollWheel, event: event)
        XCTAssertEqual(mappingEvent, .scroll(.down))
    }

    func testMappingEventPixelUnitUpScroll() throws {
        let event = try XCTUnwrap(
            CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 50, wheel2: 0, wheel3: 0)
        )
        let mappingEvent = MappingEvent(cgEventType: .scrollWheel, event: event)
        XCTAssertEqual(mappingEvent, .scroll(.up))
    }

    func testMappingEventPixelUnitDownScroll() throws {
        let event = try XCTUnwrap(
            CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -50, wheel2: 0, wheel3: 0)
        )
        let mappingEvent = MappingEvent(cgEventType: .scrollWheel, event: event)
        XCTAssertEqual(mappingEvent, .scroll(.down))
    }

    func testMappingEventZeroDeltaReturnsNil() throws {
        let event = try XCTUnwrap(
            CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0)
        )
        let mappingEvent = MappingEvent(cgEventType: .scrollWheel, event: event)
        XCTAssertNil(mappingEvent, "Zero delta không có hướng → nil")
    }
}
