import AppKit
import SwiftUI
import XCTest

@MainActor
final class ClipboardPanelAppKitRowPressTests: XCTestCase {
    private var window: NSWindow!

    override func setUp() {
        super.setUp()
        window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 200, height: 100),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
    }

    override func tearDown() {
        window.orderOut(nil)
        window = nil
        super.tearDown()
    }

    private func makeMouseEvent(
        type: NSEvent.EventType,
        location: NSPoint = NSPoint(x: 10, y: 10),
        deltaX: CGFloat = 0,
        deltaY: CGFloat = 0
    ) -> NSEvent {
        if type == .leftMouseDragged {
            let cgEvent = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseDragged,
                mouseCursorPosition: CGPoint(x: location.x, y: location.y),
                mouseButton: .left
            )
            cgEvent?.setDoubleValueField(.mouseEventDeltaX, value: Double(deltaX))
            cgEvent?.setDoubleValueField(.mouseEventDeltaY, value: Double(deltaY))
            if let cgEvent, let event = NSEvent(cgEvent: cgEvent) {
                return event
            }
        }

        return NSEvent.mouseEvent(
            with: type,
            location: location,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1.0
        )!
    }

    func testRowPressNSViewTapWhenReleasedInsideBounds() {
        let view = ClipboardRowPressNSView(frame: NSRect(x: 0, y: 0, width: 100, height: 50))
        window.contentView = view

        var tapFired = false
        var longPressFired = false
        view.canPreview = false
        view.tapAction = { tapFired = true }
        view.longPressAction = { longPressFired = true }

        let downEvent = makeMouseEvent(type: .leftMouseDown, location: NSPoint(x: 20, y: 20))
        view.mouseDown(with: downEvent)
        XCTAssertFalse(tapFired)
        XCTAssertFalse(longPressFired)

        let upEvent = makeMouseEvent(type: .leftMouseUp, location: NSPoint(x: 20, y: 20))
        view.mouseUp(with: upEvent)

        XCTAssertTrue(tapFired)
        XCTAssertFalse(longPressFired)
    }

    func testRowPressNSViewDoesNotTapWhenReleasedOutsideBounds() {
        let view = ClipboardRowPressNSView(frame: NSRect(x: 0, y: 0, width: 100, height: 50))
        window.contentView = view

        var tapFired = false
        view.tapAction = { tapFired = true }

        let downEvent = makeMouseEvent(type: .leftMouseDown, location: NSPoint(x: 20, y: 20))
        view.mouseDown(with: downEvent)

        let upEvent = makeMouseEvent(type: .leftMouseUp, location: NSPoint(x: 500, y: 500))
        view.mouseUp(with: upEvent)

        XCTAssertFalse(tapFired)
    }

    func testRowPressNSViewDragCancelsLongPress() {
        let view = ClipboardRowPressNSView(frame: NSRect(x: 0, y: 0, width: 100, height: 50))
        window.contentView = view

        var longPressFired = false
        view.canPreview = true
        view.longPressAction = { longPressFired = true }

        let downEvent = makeMouseEvent(type: .leftMouseDown, location: NSPoint(x: 20, y: 20))
        view.mouseDown(with: downEvent)

        let dragEvent = makeMouseEvent(type: .leftMouseDragged, location: NSPoint(x: 40, y: 20), deltaX: 25, deltaY: 0)
        view.mouseDragged(with: dragEvent)

        // Directly invoking fireLongPress after drag cancellation should not fire action
        view.fireLongPress()
        XCTAssertFalse(longPressFired)
    }

    func testRowPressNSViewFireLongPressDirectly() {
        let view = ClipboardRowPressNSView(frame: NSRect(x: 0, y: 0, width: 100, height: 50))
        window.contentView = view

        var longPressFired = false
        view.canPreview = true
        view.longPressAction = { longPressFired = true }

        let downEvent = makeMouseEvent(type: .leftMouseDown, location: NSPoint(x: 20, y: 20))
        view.mouseDown(with: downEvent)
        XCTAssertFalse(longPressFired)

        view.fireLongPress()
        XCTAssertTrue(longPressFired)
    }

    func testRowPressNSViewFireLongPressWhenWindowIsNilCancels() {
        let view = ClipboardRowPressNSView(frame: NSRect(x: 0, y: 0, width: 100, height: 50))
        // Not added to window
        var longPressFired = false
        view.canPreview = true
        view.longPressAction = { longPressFired = true }

        let downEvent = makeMouseEvent(type: .leftMouseDown, location: NSPoint(x: 20, y: 20))
        view.mouseDown(with: downEvent)

        view.fireLongPress()
        XCTAssertFalse(longPressFired)
    }

    func testRowPressNSViewRemovesFromWindowCancelsScheduledPress() {
        let view = ClipboardRowPressNSView(frame: NSRect(x: 0, y: 0, width: 100, height: 50))
        window.contentView = view

        var longPressFired = false
        view.canPreview = true
        view.longPressAction = { longPressFired = true }

        let downEvent = makeMouseEvent(type: .leftMouseDown, location: NSPoint(x: 20, y: 20))
        view.mouseDown(with: downEvent)

        view.removeFromSuperview()
        XCTAssertNil(view.window)

        view.fireLongPress()
        XCTAssertFalse(longPressFired)
    }

    func testRowPressNSViewDelayedLongPressTimer() {
        let view = ClipboardRowPressNSView(frame: NSRect(x: 0, y: 0, width: 100, height: 50))
        view.longPressDelay = 0.02
        window.contentView = view

        let expectation = expectation(description: "long press fires via perform selector")
        view.canPreview = true
        view.longPressAction = {
            expectation.fulfill()
        }

        let downEvent = makeMouseEvent(type: .leftMouseDown, location: NSPoint(x: 20, y: 20))
        view.mouseDown(with: downEvent)

        wait(for: [expectation], timeout: 0.15)
    }

    func testClipboardRowPressViewRepresentable() {
        var tapCalled = false
        var longPressCalled = false

        let representable = ClipboardRowPressView(
            canPreview: true,
            tapAction: { tapCalled = true },
            longPressAction: { longPressCalled = true }
        )

        let hostingView = NSHostingView(rootView: representable)
        hostingView.frame = NSRect(x: 0, y: 0, width: 120, height: 40)
        window.contentView = hostingView
        hostingView.layout()

        // Find the embedded ClipboardRowPressNSView
        func findRowPressView(in view: NSView) -> ClipboardRowPressNSView? {
            if let target = view as? ClipboardRowPressNSView {
                return target
            }
            for subview in view.subviews {
                if let found = findRowPressView(in: subview) {
                    return found
                }
            }
            return nil
        }

        let rowPressView = findRowPressView(in: hostingView)
        XCTAssertNotNil(rowPressView)
        XCTAssertTrue(rowPressView?.canPreview == true)

        rowPressView?.tapAction?()
        XCTAssertTrue(tapCalled)

        rowPressView?.longPressAction?()
        XCTAssertTrue(longPressCalled)
    }
}
