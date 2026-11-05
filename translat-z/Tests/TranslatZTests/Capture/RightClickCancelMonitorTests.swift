import AppKit
@testable import TranslatZ
import XCTest

@MainActor
final class RightClickCancelMonitorTests: XCTestCase {
    func testGlobalRightMouseDownTriggersCancel() throws {
        var cancelCalled = false
        var installedMask: NSEvent.EventTypeMask?
        var eventHandler: ((NSEvent) -> Void)?
        var removedMonitor: Any?

        let fakeToken = "FakeMonitorToken" as AnyObject

        let monitor = ScreenCaptureRightClickCancelMonitor(
            cancelCapture: { cancelCalled = true },
            pollingInterval: 0.1,
            hidButtonState: { _, _ in false },
            globalEventMonitorInstaller: { mask, handler in
                installedMask = mask
                eventHandler = handler
                return fakeToken
            },
            globalEventMonitorRemover: { token in
                removedMonitor = token
            },
            timerScheduler: { _, _ in {} }
        )

        monitor.start()
        XCTAssertTrue(monitor.isRunning)
        XCTAssertEqual(installedMask, [.rightMouseDown])
        XCTAssertNotNil(eventHandler)
        XCTAssertFalse(cancelCalled)

        // Calling start again is idempotent
        monitor.start()
        XCTAssertTrue(monitor.isRunning)

        // Simulate secondary click via global NSEvent
        let dummyEvent = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1.0
        ))

        eventHandler?(dummyEvent)

        XCTAssertTrue(cancelCalled)
        XCTAssertFalse(monitor.isRunning)
        XCTAssertNotNil(removedMonitor)
    }

    func testHidPollingTriggersCancel() {
        var cancelCalled = false
        var timerTick: (() -> Void)?
        var hidRightPressed = false

        let monitor = ScreenCaptureRightClickCancelMonitor(
            cancelCapture: { cancelCalled = true },
            pollingInterval: 0.02,
            hidButtonState: { _, button in
                button == .right && hidRightPressed
            },
            globalEventMonitorInstaller: { _, _ in nil },
            globalEventMonitorRemover: { _ in },
            timerScheduler: { _, tick in
                timerTick = tick
                return {}
            }
        )

        monitor.start()
        XCTAssertTrue(monitor.isRunning)

        // Tick with button unpressed
        timerTick?()
        XCTAssertFalse(cancelCalled)
        XCTAssertTrue(monitor.isRunning)

        // Press right button and tick
        hidRightPressed = true
        timerTick?()

        XCTAssertTrue(cancelCalled)
        XCTAssertFalse(monitor.isRunning)
    }

    func testStopCancelsTimerAndRemovesMonitor() {
        var timerCancelled = false
        var removedToken: Any?
        let fakeToken = "Token" as AnyObject

        let monitor = ScreenCaptureRightClickCancelMonitor(
            cancelCapture: {},
            pollingInterval: 0.05,
            hidButtonState: { _, _ in false },
            globalEventMonitorInstaller: { _, _ in fakeToken },
            globalEventMonitorRemover: { token in removedToken = token },
            timerScheduler: { _, _ in
                { timerCancelled = true }
            }
        )

        monitor.start()
        XCTAssertTrue(monitor.isRunning)

        monitor.stop()
        XCTAssertFalse(monitor.isRunning)
        XCTAssertTrue(timerCancelled)
        XCTAssertNotNil(removedToken)

        // Calling stop again is safe
        monitor.stop()
        XCTAssertFalse(monitor.isRunning)
    }

    func testGlobalEventMonitorFiresFromBackgroundThread() {
        var cancelCalled = false
        var eventHandler: ((NSEvent) -> Void)?
        let exp = expectation(description: "Cancel called on main actor")

        let monitor = ScreenCaptureRightClickCancelMonitor(
            cancelCapture: {
                cancelCalled = true
                exp.fulfill()
            },
            pollingInterval: 0.1,
            hidButtonState: { _, _ in false },
            globalEventMonitorInstaller: { _, handler in
                eventHandler = handler
                return "Token" as AnyObject
            },
            globalEventMonitorRemover: { _ in },
            timerScheduler: { _, _ in {} }
        )

        monitor.start()

        guard let dummyEvent = NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1.0
        ) else {
            XCTFail("Failed to create dummy event")
            return
        }

        DispatchQueue.global().async {
            eventHandler?(dummyEvent)
        }

        wait(for: [exp], timeout: 1.0)
        XCTAssertTrue(cancelCalled)
    }

    func testDefaultMonitorInstantiationAndLifecycle() {
        let monitor = ScreenCaptureRightClickCancelMonitor {}
        XCTAssertFalse(monitor.isRunning)
        monitor.start()
        XCTAssertTrue(monitor.isRunning)
        monitor.stop()
        XCTAssertFalse(monitor.isRunning)
    }
}
