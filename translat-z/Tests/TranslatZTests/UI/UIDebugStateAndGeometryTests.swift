@testable import TranslatZ
import XCTest

final class UIDebugStateAndGeometryTests: XCTestCase {
    func testDragStateMachineIgnoresFinishWhenDragStartNil() {
        var sm = UIDebugDragStateMachine()
        XCTAssertNil(sm.dragStart)
        let action = sm.finishDrag(at: CGPoint(x: 10, y: 10))
        XCTAssertEqual(action, .none)
        XCTAssertNil(sm.pendingCorner)
    }

    func testDragStateMachineRectangleDrag() {
        var sm = UIDebugDragStateMachine(dragThreshold: 3)
        sm.startDrag(at: CGPoint(x: 10, y: 10))
        let updateAction = sm.updateDrag(to: CGPoint(x: 20, y: 25))
        XCTAssertEqual(updateAction, .updateDrag(start: CGPoint(x: 10, y: 10), current: CGPoint(x: 20, y: 25)))
        let finishAction = sm.finishDrag(at: CGPoint(x: 20, y: 25))
        XCTAssertEqual(finishAction, .setRectangle(start: CGPoint(x: 10, y: 10), end: CGPoint(x: 20, y: 25)))
        XCTAssertNil(sm.dragStart)
    }

    func testDragStateMachineCornerClicks() {
        var sm = UIDebugDragStateMachine(cornerThreshold: 6)
        sm.startDrag(at: CGPoint(x: 5, y: 5))
        // Mouse up without drag exceeding threshold
        let firstClick = sm.finishDrag(at: CGPoint(x: 5, y: 5))
        XCTAssertEqual(firstClick, .setPendingCorner(CGPoint(x: 5, y: 5)))
        XCTAssertEqual(sm.pendingCorner, CGPoint(x: 5, y: 5))

        // Second click
        sm.startDrag(at: CGPoint(x: 20, y: 20))
        let secondClick = sm.finishDrag(at: CGPoint(x: 20, y: 20))
        XCTAssertEqual(secondClick, .setRectangle(start: CGPoint(x: 5, y: 5), end: CGPoint(x: 20, y: 20)))
        XCTAssertNil(sm.pendingCorner)
    }

    func testDragStateMachineResetPendingCorner() {
        var sm = UIDebugDragStateMachine()
        sm.startDrag(at: CGPoint(x: 5, y: 5))
        _ = sm.finishDrag(at: CGPoint(x: 5, y: 5))
        XCTAssertNotNil(sm.pendingCorner)
        sm.resetPendingCorner()
        XCTAssertNil(sm.pendingCorner)
    }

    func testGeometryFittedImageRect() {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 100)
        let imageSize = CGSize(width: 100, height: 100)
        let fitted = UIDebugGeometry.fittedImageRect(imageSize: imageSize, bounds: bounds)
        XCTAssertEqual(fitted.width, 100)
        XCTAssertEqual(fitted.height, 100)
        XCTAssertEqual(fitted.origin.x, 50)
        XCTAssertEqual(fitted.origin.y, 0)
    }

    func testGeometryNormalizedRect() {
        let imageRect = CGRect(x: 0, y: 0, width: 100, height: 100)
        let norm = UIDebugGeometry.normalizedRect(from: CGPoint(x: 10, y: 20), to: CGPoint(x: 60, y: 70), in: imageRect)
        XCTAssertEqual(norm.origin.x, 0.1, accuracy: 0.001)
        XCTAssertEqual(norm.origin.y, 0.2, accuracy: 0.001)
        XCTAssertEqual(norm.width, 0.5, accuracy: 0.001)
        XCTAssertEqual(norm.height, 0.5, accuracy: 0.001)
    }
}
