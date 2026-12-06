import AppKit
import AppzHotKey
import CoreGraphics
import QuartzCore
import TapMouseCore
import XCTest

@MainActor
final class ActionRunnerKeyboardTests: XCTestCase {
    private struct CapturedEvent {
        let event: CGEvent
        let target: EventPostTarget
        let time: TimeInterval
    }

    func testShortcutPostingSequenceOrderAndTimingNonBlocking() {
        let scheduler = ManualScheduler()
        var captured: [CapturedEvent] = []

        let runner = ActionRunner(
            scheduler: scheduler,
            eventPoster: { event, target in
                captured.append(CapturedEvent(event: event, target: target, time: scheduler.now))
            },
            isAccessibilityTrusted: { true }
        )

        let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: 9, keyLabel: "v")

        let startTime = CACurrentMediaTime()
        runner.run(shortcut)
        let elapsed = CACurrentMediaTime() - startTime

        // Item 1 requirement: call returns without sleeping (elapsed < 10 ms)
        XCTAssertLessThan(elapsed, 0.010, "ActionRunner.run should return without blocking the caller thread")

        // At t = 0: only keyDown should be posted immediately
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(captured[0].target, .tap(.cghidEventTap))
        XCTAssertEqual(captured[0].event.type, .keyDown)
        XCTAssertEqual(captured[0].time, 0.0, accuracy: 0.0001)
        XCTAssertTrue(captured[0].event.flags.contains(.maskCommand))
        XCTAssertEqual(scheduler.pendingCount, 1)

        // Advance 7ms: keyUp must not be posted early
        scheduler.advance(by: 0.007)
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(scheduler.pendingCount, 1)

        // Advance 1ms (total 8ms): keyUp is due now
        scheduler.advance(by: 0.001)
        XCTAssertEqual(captured.count, 2)
        XCTAssertEqual(captured[1].target, .tap(.cghidEventTap))
        XCTAssertEqual(captured[1].event.type, .keyUp)
        XCTAssertEqual(captured[1].time, 0.008, accuracy: 0.0001)
        XCTAssertTrue(captured[1].event.flags.contains(.maskCommand))
        XCTAssertEqual(scheduler.pendingCount, 0)
    }

    func testModifierOnlyPreservesHeldModifiersAndUsesProperKeyCode() {
        let scheduler = ManualScheduler()
        var captured: [CapturedEvent] = []

        // Simulate user holding Shift while pressing Command
        let runner = ActionRunner(
            scheduler: scheduler,
            eventPoster: { event, target in
                captured.append(CapturedEvent(event: event, target: target, time: scheduler.now))
            },
            isAccessibilityTrusted: { true },
            currentModifierFlags: { .maskShift }
        )

        // Command modifier-only shortcut with arbitrary 0 keyCode
        let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: 0, keyLabel: "")

        let startTime = CACurrentMediaTime()
        runner.run(shortcut)
        let elapsed = CACurrentMediaTime() - startTime

        // Call returns without sleeping
        XCTAssertLessThan(elapsed, 0.010, "Modifier-only action must return without sleeping")

        // At t = 0: modifierDown posted immediately
        XCTAssertEqual(captured.count, 1)
        XCTAssertEqual(captured[0].target, .tap(.cghidEventTap))
        XCTAssertEqual(captured[0].event.type, .flagsChanged)
        XCTAssertEqual(captured[0].time, 0.0, accuracy: 0.0001)

        // Virtual key code must be 55 (Command), NOT 0
        let downKeyCode = captured[0].event.getIntegerValueField(.keyboardEventKeycode)
        XCTAssertEqual(downKeyCode, 55, "Modifier-only should use proper virtual key code 55 for Command")

        // Down flags should include both held Shift and new Command
        let downFlags = captured[0].event.flags
        XCTAssertTrue(downFlags.contains(.maskShift), "Held Shift modifier must be preserved on down")
        XCTAssertTrue(downFlags.contains(.maskCommand), "Command modifier must be added on down")
        XCTAssertEqual(scheduler.pendingCount, 1)

        // Advance 11ms: modifierUp must not be posted early
        scheduler.advance(by: 0.011)
        XCTAssertEqual(captured.count, 1)

        // Advance 1ms (total 12ms): modifierUp is due
        scheduler.advance(by: 0.001)
        XCTAssertEqual(captured.count, 2)
        XCTAssertEqual(captured[1].target, .tap(.cghidEventTap))
        XCTAssertEqual(captured[1].event.type, .flagsChanged)
        XCTAssertEqual(captured[1].time, 0.012, accuracy: 0.0001)

        let upKeyCode = captured[1].event.getIntegerValueField(.keyboardEventKeycode)
        XCTAssertEqual(upKeyCode, 55, "ModifierUp should use proper virtual key code 55 for Command")

        // Up flags should preserve held Shift and remove Command (NOT reset to [])
        let upFlags = captured[1].event.flags
        XCTAssertTrue(upFlags.contains(.maskShift), "Held Shift modifier must NOT be wiped by modifierUp")
        XCTAssertFalse(upFlags.contains(.maskCommand), "Command modifier must be released on modifierUp")
        XCTAssertEqual(scheduler.pendingCount, 0)
    }

    /// Modifier-only nhiều phím: `AppzShortcut` xếp Control → Option → Shift → Command, nhưng phím vật lý
    /// được post phải ưu tiên Command như hành vi trước khi dùng kiểu dùng chung.
    func testModifierOnlyPrefersCommandPhysicalKey() {
        let scheduler = ManualScheduler()
        var captured: [CapturedEvent] = []

        let runner = ActionRunner(
            scheduler: scheduler,
            eventPoster: { event, target in
                captured.append(CapturedEvent(event: event, target: target, time: scheduler.now))
            },
            isAccessibilityTrusted: { true }
        )

        let shortcut = AppzShortcut.tapMouse(modifiers: [.command, .option], keyCode: 0, keyLabel: "")
        XCTAssertTrue(shortcut.isModifierOnly)

        runner.run(shortcut)
        XCTAssertEqual(captured.count, 1)

        let downKeyCode = captured[0].event.getIntegerValueField(.keyboardEventKeycode)
        XCTAssertEqual(downKeyCode, 55, "Modifier-only ⌘⌥ must post the Command key (55)")
        XCTAssertTrue(captured[0].event.flags.contains(.maskCommand))
        XCTAssertTrue(captured[0].event.flags.contains(.maskAlternate))
    }

    func testPrivilegedFallbacksSkippedWhenAccessibilityNotTrusted() {
        let scheduler = ManualScheduler()
        var captured: [CapturedEvent] = []

        let runner = ActionRunner(
            scheduler: scheduler,
            eventPoster: { event, target in
                captured.append(CapturedEvent(event: event, target: target, time: scheduler.now))
            },
            isAccessibilityTrusted: { false }
        )

        let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: 9, keyLabel: "v")
        runner.run(shortcut)

        // Advance well beyond all potential fallback delays
        scheduler.advance(by: 1.0)

        // Only session tap keyDown and keyUp should be posted. Privileged fallbacks are skipped.
        XCTAssertEqual(captured.count, 2)
        XCTAssertEqual(captured[0].target, .tap(.cgSessionEventTap))
        XCTAssertEqual(captured[1].target, .tap(.cgSessionEventTap))
        XCTAssertFalse(captured.contains(where: { $0.target == .tap(.cghidEventTap) }))
        XCTAssertFalse(captured.contains(where: {
            if case .pid = $0.target {
                return true
            }
            return false
        }))
    }
}
