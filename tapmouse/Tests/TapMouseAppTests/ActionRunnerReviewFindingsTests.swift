import AppKit
import AppzHotKey
import CoreGraphics
import QuartzCore
import TapMouseCore
import XCTest

@MainActor
final class ActionRunnerReviewFindingsTests: XCTestCase {
    private final class Box<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var _value: T

        init(_ value: T) {
            _value = value
        }

        var value: T {
            get {
                lock.lock()
                defer { lock.unlock() }
                return _value
            }
            set {
                lock.lock()
                defer { lock.unlock() }
                _value = newValue
            }
        }
    }

    // MARK: - E1: arrangeFrontWindow non-blocking scheduling via scheduler

    func testArrangeFrontWindowReturnsWithoutSleepingAndExecutesAfterSchedulerAdvance() {
        let scheduler = ManualScheduler()
        let dummyApp = NSRunningApplication.current
        let axWorkExecuted = Box(false)
        let executedArrangement = Box<WindowArrangement?>(nil)

        let runner = ActionRunner(
            scheduler: scheduler,
            frontmostApplicationProvider: { dummyApp },
            rememberedApplicationProvider: { dummyApp },
            bundleIdentifierProvider: { dummyApp.bundleIdentifier },
            onPerformWindowArrangement: { arrangement, _ in
                axWorkExecuted.value = true
                executedArrangement.value = arrangement
            }
        )

        let startTime = CACurrentMediaTime()
        runner.arrangeFrontWindow(.leftHalf)
        let elapsed = CACurrentMediaTime() - startTime

        // arrangeFrontWindow must return without sleeping (elapsed < 10 ms with ManualScheduler)
        XCTAssertLessThan(elapsed, 0.010, "arrangeFrontWindow should return immediately without blocking")
        XCTAssertEqual(scheduler.pendingCount, 1, "Arrangement must schedule continuation on scheduler")
        XCTAssertFalse(axWorkExecuted.value, "AX work must not execute before scheduler advances")

        // Advance 24ms: should not execute yet
        scheduler.advance(by: 0.024)
        XCTAssertFalse(axWorkExecuted.value)
        XCTAssertEqual(scheduler.pendingCount, 1)

        // Advance remaining 1ms (total 25ms): continuation executes
        scheduler.advance(by: 0.001)
        XCTAssertTrue(axWorkExecuted.value, "AX work must execute after scheduler advance")
        XCTAssertEqual(executedArrangement.value, .leftHalf)
        XCTAssertEqual(scheduler.pendingCount, 0)
    }

    func testArrangeFrontWindowExecutesImmediatelyWhenTapMouseNotFrontmost() {
        let scheduler = ManualScheduler()
        let dummyApp = NSRunningApplication.current
        let axWorkExecuted = Box(false)

        let runner = ActionRunner(
            scheduler: scheduler,
            frontmostApplicationProvider: { dummyApp },
            rememberedApplicationProvider: { dummyApp },
            bundleIdentifierProvider: { "com.different.app" },
            onPerformWindowArrangement: { _, _ in
                axWorkExecuted.value = true
            }
        )

        let startTime = CACurrentMediaTime()
        runner.arrangeFrontWindow(.rightHalf)
        let elapsed = CACurrentMediaTime() - startTime

        XCTAssertLessThan(elapsed, 0.010)
        XCTAssertEqual(scheduler.pendingCount, 0, "No delayed continuation needed when not frontmost")
        XCTAssertTrue(axWorkExecuted.value, "AX work executes immediately when external app is already frontmost")
    }

    // MARK: - E2: postMediaKey routing through eventPoster with eventSourceTag

    func testPostMediaKeyRoutesThroughEventPosterWithEventSourceTag() {
        var captured: [(CGEvent, EventPostTarget)] = []
        let runner = ActionRunner(
            eventPoster: { event, target in
                captured.append((event, target))
            }
        )

        runner.postMediaKey(16) // Media key

        XCTAssertEqual(captured.count, 2, "postMediaKey should route both key-down and key-up through eventPoster")
        guard captured.count == 2 else { return }

        XCTAssertEqual(captured[0].1, .tap(.cghidEventTap))
        XCTAssertEqual(captured[1].1, .tap(.cghidEventTap))
        XCTAssertEqual(
            captured[0].0.getIntegerValueField(.eventSourceUserData),
            TapMouseConstants.eventSourceTag,
            "Down media key event should be tagged with eventSourceTag"
        )
        XCTAssertEqual(
            captured[1].0.getIntegerValueField(.eventSourceUserData),
            TapMouseConstants.eventSourceTag,
            "Up media key event should be tagged with eventSourceTag"
        )
    }

    // MARK: - E3: Function modifier key code resolution

    func testFunctionModifierResolvesToKeyCode63() {
        var captured: [CGEvent] = []
        let runner = ActionRunner(
            eventPoster: { event, _ in
                captured.append(event)
            },
            isAccessibilityTrusted: { true }
        )

        let shortcut = AppzShortcut.tapMouse(modifiers: [.function], keyCode: 0, keyLabel: "")
        runner.run(shortcut)

        XCTAssertFalse(captured.isEmpty)
        guard let downEvent = captured.first else { return }
        let resolvedCode = downEvent.getIntegerValueField(.keyboardEventKeycode)
        XCTAssertEqual(resolvedCode, 63, "Function modifier must resolve to key code 63")
    }

    // MARK: - E4: logRememberedFrontAppIfChanged under single lock acquisition

    func testLogRememberedFrontAppIfChangedUpdatesKeyAndDeduplicates() {
        let app = NSRunningApplication.current
        let expectedKey = "\(app.bundleIdentifier ?? "no-bundle-id"):\(app.processIdentifier)"

        // Reset state
        ActionRunner.lastLoggedExternalAppKey = nil

        // First call sets key
        ActionRunner.logRememberedFrontAppIfChanged(app)
        XCTAssertEqual(ActionRunner.lastLoggedExternalAppKey, expectedKey)

        // Second call with same app does not change key
        ActionRunner.logRememberedFrontAppIfChanged(app)
        XCTAssertEqual(ActionRunner.lastLoggedExternalAppKey, expectedKey)
    }

    func testLogRememberedFrontAppIfChangedThreadSafety() {
        let app = NSRunningApplication.current
        ActionRunner.lastLoggedExternalAppKey = nil

        DispatchQueue.concurrentPerform(iterations: 100) { _ in
            ActionRunner.logRememberedFrontAppIfChanged(app)
        }

        let expectedKey = "\(app.bundleIdentifier ?? "no-bundle-id"):\(app.processIdentifier)"
        XCTAssertEqual(ActionRunner.lastLoggedExternalAppKey, expectedKey)
    }
}
