import AppKit
import SwiftUI
@testable import TranslatZ
import XCTest

@MainActor
final class UIDebugCapturePreviewTests: XCTestCase {
    private var window: NSWindow!
    private var view: UIDebugCapturePreviewNSView!
    private let testImage = NSImage(size: NSSize(width: 200, height: 100))

    override func setUp() {
        super.setUp()
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        view = UIDebugCapturePreviewNSView()
        view.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        window.contentView = view
    }

    override func tearDown() {
        view.stopDragTracking()
        view.viewWillMove(toWindow: nil)
        window.contentView = nil
        window = nil
        view = nil
        super.tearDown()
    }

    private func makeMouseEvent(type: NSEvent.EventType, location: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(
            with: type,
            location: location,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1.0
        )!
    }

    func testNSViewBasicProperties() {
        XCTAssertTrue(view.isFlipped)
        XCTAssertTrue(view.acceptsFirstResponder)
        XCTAssertFalse(view.mouseDownCanMoveWindow)
        XCTAssertTrue(view.acceptsFirstMouse(for: nil))
    }

    func testDrawEmptyStateWhenImageIsNil() {
        view.image = nil
        let canvas = NSImage(size: view.bounds.size)
        canvas.lockFocus()
        view.draw(view.bounds)
        canvas.unlockFocus()
    }

    func testDrawWithImageAndIssueOverlays() {
        view.image = testImage

        let issueSelected = UIDebugIssue(
            number: 1,
            normalizedRect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3),
            note: "Selected issue"
        )
        let issueUnselected = UIDebugIssue(
            number: 2,
            normalizedRect: CGRect(x: 0.5, y: 0.5, width: 0.2, height: 0.2),
            note: "Unselected issue"
        )
        let issueWithoutRect = UIDebugIssue(number: 3)

        view.issues = [issueSelected, issueUnselected, issueWithoutRect]
        view.selectedIssueID = issueSelected.id
        view.pendingCorner = CGPoint(x: 50, y: 50)

        let canvas = NSImage(size: view.bounds.size)
        canvas.lockFocus()
        view.draw(view.bounds)
        canvas.unlockFocus()
    }

    func testMouseDownIgnoredWhenImageIsNil() {
        view.image = nil
        let event = makeMouseEvent(type: .leftMouseDown, location: NSPoint(x: 100, y: 100))
        view.mouseDown(with: event)

        XCTAssertNil(view.stateMachine.dragStart)
        XCTAssertNil(view.dragTrackingTimer)
    }

    func testMouseDownIgnoredWhenClickOutsideImageRect() {
        // Image is fitted inside bounds; click far outside
        view.image = NSImage(size: NSSize(width: 50, height: 50))
        let event = makeMouseEvent(type: .leftMouseDown, location: NSPoint(x: 5, y: 5))
        view.mouseDown(with: event)

        XCTAssertNil(view.stateMachine.dragStart)
        XCTAssertNil(view.dragTrackingTimer)
    }

    func testMouseDragAndUpRectangleFlow() {
        view.image = testImage // fitted rect fills bounds with scale

        struct DragChange {
            let start: CGPoint
            let end: CGPoint
            let imageRect: CGRect
        }
        var updatedRect: DragChange?
        view.onRectangleChanged = { start, end, imageRect in
            updatedRect = DragChange(start: start, end: end, imageRect: imageRect)
        }

        var reportedCorner: CGPoint?
        view.onPendingCornerChanged = { corner in
            reportedCorner = corner
        }

        // Mouse Down at center
        let downPoint = NSPoint(x: 200, y: 150)
        view.mouseDown(with: makeMouseEvent(type: .leftMouseDown, location: downPoint))
        XCTAssertNotNil(view.stateMachine.dragStart)
        XCTAssertNotNil(view.dragTrackingTimer)

        // Mouse Drag beyond threshold
        let dragPoint = NSPoint(x: 250, y: 190)
        view.mouseDragged(with: makeMouseEvent(type: .leftMouseDragged, location: dragPoint))
        XCTAssertNotNil(updatedRect)
        XCTAssertNil(reportedCorner)

        // Mouse Up
        let upPoint = NSPoint(x: 260, y: 200)
        view.mouseUp(with: makeMouseEvent(type: .leftMouseUp, location: upPoint))

        XCTAssertNil(view.stateMachine.dragStart)
        XCTAssertNil(view.dragTrackingTimer)
        XCTAssertNotNil(updatedRect)
    }

    func testCornerClicksWorkflow() {
        view.image = testImage

        var reportedCorner: CGPoint?
        view.onPendingCornerChanged = { corner in
            reportedCorner = corner
        }

        var reportedRect: (start: CGPoint, end: CGPoint)?
        view.onRectangleChanged = { start, end, _ in
            reportedRect = (start, end)
        }

        // First click (mouse down then mouse up at same spot, no drag)
        let corner1 = NSPoint(x: 150, y: 150)
        view.mouseDown(with: makeMouseEvent(type: .leftMouseDown, location: corner1))
        view.mouseUp(with: makeMouseEvent(type: .leftMouseUp, location: corner1))

        XCTAssertNotNil(view.pendingCorner)
        XCTAssertNotNil(reportedCorner)
        XCTAssertNil(reportedRect)

        // Second click at different corner
        let corner2 = NSPoint(x: 220, y: 220)
        view.mouseDown(with: makeMouseEvent(type: .leftMouseDown, location: corner2))
        view.mouseUp(with: makeMouseEvent(type: .leftMouseUp, location: corner2))

        XCTAssertNil(view.pendingCorner)
        XCTAssertNotNil(reportedRect)
        // In flipped NSView inside NSWindow (height 300):
        // (150, 150) -> flipped (150, 150)
        // (220, 220) -> flipped (220, 80)
        let convertedCorner1 = CGPoint(x: 150, y: 150)
        let convertedCorner2 = CGPoint(x: 220, y: 80)
        XCTAssertEqual(reportedRect?.start, convertedCorner1)
        XCTAssertEqual(reportedRect?.end, convertedCorner2)
    }

    func testResetPendingCorner() {
        view.image = testImage
        view.pendingCorner = CGPoint(x: 80, y: 80)
        XCTAssertNotNil(view.pendingCorner)

        view.resetPendingCorner()
        XCTAssertNil(view.pendingCorner)
    }

    func testMouseInteractionsWhenImageIsNilSafelyIgnored() {
        view.image = nil
        let event = makeMouseEvent(type: .leftMouseDragged, location: NSPoint(x: 10, y: 10))
        view.mouseDragged(with: event)
        view.mouseUp(with: event)
        // No crash or state mutation
    }

    func testMouseDraggedIgnoredWhenDragStartIsNil() {
        view.image = testImage
        let event = makeMouseEvent(type: .leftMouseDragged, location: NSPoint(x: 10, y: 10))
        view.mouseDragged(with: event)
        XCTAssertNil(view.stateMachine.dragStart)
    }

    func testViewWillMoveToNilWindowStopsTimer() {
        view.image = testImage
        view.mouseDown(with: makeMouseEvent(type: .leftMouseDown, location: NSPoint(x: 200, y: 150)))
        XCTAssertNotNil(view.dragTrackingTimer)

        view.viewWillMove(toWindow: nil)
        XCTAssertNil(view.dragTrackingTimer)
    }

    func testTrackCurrentMousePositionHandlesBranches() {
        // Branch 1: image is nil -> stops tracking
        view.image = nil
        view.startDragTracking()
        XCTAssertNotNil(view.dragTrackingTimer)
        view.trackCurrentMousePosition()
        XCTAssertNil(view.dragTrackingTimer)

        // Branch 2: dragStart is nil -> stops tracking
        view.image = testImage
        view.startDragTracking()
        XCTAssertNotNil(view.dragTrackingTimer)
        view.trackCurrentMousePosition()
        XCTAssertNil(view.dragTrackingTimer)

        // Branch 3: dragStart != nil and mouse button bit 0 == 0 -> finishes drag
        view.mouseDown(with: makeMouseEvent(type: .leftMouseDown, location: NSPoint(x: 200, y: 150)))
        XCTAssertNotNil(view.stateMachine.dragStart)
        view.trackCurrentMousePosition()
        // finishDrag called, resetting dragStart and timer
        XCTAssertNil(view.dragTrackingTimer)
        XCTAssertNil(view.stateMachine.dragStart)
    }

    func testCoordinatorSetSelectedIssueRect() throws {
        var issues = [
            UIDebugIssue(number: 1),
            UIDebugIssue(number: 2)
        ]
        var selectedID: UUID? = issues[0].id

        let issuesBinding = Binding(get: { issues }, set: { issues = $0 })
        let selectedBinding = Binding(get: { selectedID }, set: { selectedID = $0 })

        let coordinator = UIDebugCapturePreview.Coordinator(
            issues: issuesBinding,
            selectedIssueID: selectedBinding
        )

        coordinator.setSelectedIssueRect(
            from: CGPoint(x: 10, y: 20),
            to: CGPoint(x: 60, y: 70),
            in: CGRect(x: 0, y: 0, width: 100, height: 100)
        )

        let rect = try XCTUnwrap(issues[0].normalizedRect)
        XCTAssertEqual(rect.origin.x, 0.1, accuracy: 0.001)
        XCTAssertEqual(rect.origin.y, 0.2, accuracy: 0.001)

        // When selectedID is not found or nil
        selectedID = UUID()
        coordinator.setSelectedIssueRect(
            from: CGPoint(x: 0, y: 0),
            to: CGPoint(x: 10, y: 10),
            in: CGRect(x: 0, y: 0, width: 100, height: 100)
        )
        // Nothing changed for index 0 or 1
        XCTAssertNil(issues[1].normalizedRect)
    }

    func testApplyUpdatesResetsPendingCornerOnSelectionChange() {
        var issues = [UIDebugIssue(number: 1), UIDebugIssue(number: 2)]
        var coordinatorSelectedID: UUID? = issues[0].id

        let coordinator = UIDebugCapturePreview.Coordinator(
            issues: Binding(get: { issues }, set: { issues = $0 }),
            selectedIssueID: Binding(get: { coordinatorSelectedID }, set: { coordinatorSelectedID = $0 })
        )
        coordinator.pendingCorner = CGPoint(x: 44, y: 44)
        view.pendingCorner = CGPoint(x: 44, y: 44)

        // Preview with a different selectedIssueID
        var newSelectedID: UUID? = issues[1].id
        let preview = UIDebugCapturePreview(
            image: testImage,
            issues: Binding(get: { issues }, set: { issues = $0 }),
            selectedIssueID: Binding(get: { newSelectedID }, set: { newSelectedID = $0 })
        )

        preview.applyUpdates(to: view, coordinator: coordinator)

        XCTAssertNil(coordinator.pendingCorner)
        XCTAssertNil(view.pendingCorner)
        XCTAssertEqual(view.selectedIssueID, issues[1].id)
        XCTAssertEqual(view.issues.count, 2)
    }
}
