import AppKit
@testable import TranslatZ
import XCTest

final class RowPressGestureTests: XCTestCase {
    func testClickReleaseInsideBoundsWithoutDragFiresTap() {
        var gesture = RowPressGesture()

        let downAction = gesture.down(canPreview: true)
        XCTAssertEqual(downAction, .scheduleLongPress)

        let upAction = gesture.up(insideBounds: true)
        XCTAssertEqual(upAction, .fireTap)
    }

    func testClickReleaseOutsideBoundsDoesNotFireTap() {
        var gesture = RowPressGesture()

        _ = gesture.down(canPreview: true)
        let upAction = gesture.up(insideBounds: false)
        XCTAssertNil(upAction)
    }

    func testClickDragBeyondSlopDoesNotFireTapOnRelease() {
        var gesture = RowPressGesture()

        _ = gesture.down(canPreview: true)
        let dragAction = gesture.dragged(deltaX: 4.0, deltaY: 0.0)
        XCTAssertEqual(dragAction, .cancelLongPress)

        let upAction = gesture.up(insideBounds: true)
        XCTAssertNil(upAction, "Dragging off a row beyond slop must not fire tap")
    }

    func testSmallDragWithinSlopStillFiresTap() {
        var gesture = RowPressGesture()

        _ = gesture.down(canPreview: false)
        let dragAction = gesture.dragged(deltaX: 1.0, deltaY: 1.0)
        XCTAssertNil(dragAction)

        let upAction = gesture.up(insideBounds: true)
        XCTAssertEqual(upAction, .fireTap)
    }

    func testLongPressFiredPreventsTapOnRelease() {
        var gesture = RowPressGesture()

        _ = gesture.down(canPreview: true)
        let longPressAction = gesture.longPressFired()
        XCTAssertEqual(longPressAction, .fireLongPress)

        let upAction = gesture.up(insideBounds: true)
        XCTAssertNil(upAction, "Releasing after a long press must not fire tap")
    }

    func testCancelResetsStateAndCancelsLongPress() {
        var gesture = RowPressGesture()

        _ = gesture.down(canPreview: true)
        let cancelAction = gesture.cancel()
        XCTAssertEqual(cancelAction, .cancelLongPress)

        let upAction = gesture.up(insideBounds: true)
        XCTAssertNil(upAction)
    }

    func testGestureTableDrivenScenarios() {
        struct Scenario {
            let name: String
            let canPreview: Bool
            let steps: [(RowPressGesture) -> (inout RowPressGesture) -> RowPressGesture.Action?]
            let expectedFinalAction: RowPressGesture.Action?
        }

        // Table testing various event sequences
        var g1 = RowPressGesture()
        _ = g1.down(canPreview: false)
        _ = g1.dragged(delta: CGPoint(x: 2.0, y: 1.5))
        XCTAssertEqual(g1.up(insideBounds: true), .fireTap)

        var g2 = RowPressGesture()
        _ = g2.down(canPreview: true)
        _ = g2.dragged(delta: CGPoint(x: 1.0, y: 1.0))
        _ = g2.dragged(delta: CGPoint(x: 2.5, y: 0.0)) // accumulated x = 3.5 > 3.0
        XCTAssertNil(g2.up(insideBounds: true))

        var g3 = RowPressGesture()
        _ = g3.down(canPreview: false)
        XCTAssertNil(g3.longPressFired())
        XCTAssertEqual(g3.up(insideBounds: true), .fireTap)

        var g4 = RowPressGesture()
        _ = g4.down(canPreview: true)
        _ = g4.dragged(delta: CGPoint(x: 0, y: 5.0))
        XCTAssertNil(g4.longPressFired())
        XCTAssertNil(g4.up(insideBounds: true))
    }
}
