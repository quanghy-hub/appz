@testable import TapMouseCore
import XCTest

final class MappingEngineTests: XCTestCase {
    private let primary = MouseButton.button3
    private let secondary = MouseButton.right
    private let action = UserAction.catalogAction(actionId: "copy")

    func testActiveComboExecutesAndConsumesSecondaryRelease() {
        let engine = MappingEngine()
        let settings = settings(blockOriginalInput: true)

        XCTAssertEqual(engine.handle(.buttonDown(primary), settings: settings), .passThrough)
        XCTAssertEqual(
            engine.handle(.buttonDown(secondary), settings: settings),
            .executeAction(action, blockOriginalInput: true)
        )
        XCTAssertEqual(
            engine.handle(.buttonUp(secondary), settings: settings),
            .consumeButtonAction(blockOriginalInput: true)
        )
        XCTAssertEqual(engine.executedActions, [action])
    }

    func testComboCanPassOriginalSecondaryInput() {
        let engine = MappingEngine()
        let settings = settings(blockOriginalInput: false)

        _ = engine.handle(.buttonDown(primary), settings: settings)
        XCTAssertEqual(
            engine.handle(.buttonDown(secondary), settings: settings),
            .executeAction(action, blockOriginalInput: false)
        )
        XCTAssertEqual(
            engine.handle(.buttonUp(secondary), settings: settings),
            .consumeButtonAction(blockOriginalInput: false)
        )
    }

    func testPrimaryReleaseClearsActiveCombo() {
        let engine = MappingEngine()
        let settings = settings()

        _ = engine.handle(.buttonDown(primary), settings: settings)
        XCTAssertTrue(engine.isActivePrimary(primary))

        XCTAssertEqual(engine.handle(.buttonUp(primary), settings: settings), .passThrough)
        XCTAssertFalse(engine.isActivePrimary(primary))
        XCTAssertEqual(engine.handle(.buttonDown(secondary), settings: settings), .passThrough)
    }

    func testDisabledPrimaryDoesNotActivateCombo() {
        let engine = MappingEngine()
        var settings = settings()
        settings.setLayerEnabled(false, for: primary)

        XCTAssertEqual(engine.handle(.buttonDown(primary), settings: settings), .passThrough)
        XCTAssertFalse(engine.isActivePrimary(primary))
        XCTAssertEqual(engine.handle(.buttonDown(secondary), settings: settings), .passThrough)
    }

    func testResetClearsActiveStateAndActionHistory() {
        let engine = MappingEngine()
        let settings = settings()
        _ = engine.handle(.buttonDown(primary), settings: settings)
        _ = engine.handle(.buttonDown(secondary), settings: settings)

        engine.reset()

        XCTAssertNil(engine.activePrimaryButton)
        XCTAssertTrue(engine.executedActions.isEmpty)
        XCTAssertEqual(engine.handle(.buttonUp(secondary), settings: settings), .passThrough)
    }

    func testConsumedSecondaryFlagTracksComboLifecycle() {
        let engine = MappingEngine()
        let settings = settings(blockOriginalInput: true)

        XCTAssertFalse(engine.isConsumedSecondary(secondary))
        _ = engine.handle(.buttonDown(primary), settings: settings)
        XCTAssertFalse(engine.isConsumedSecondary(secondary))
        _ = engine.handle(.buttonDown(secondary), settings: settings)
        // DOWN nút phụ bị combo chiếm → dragged của nó phải bị nuốt (I1),
        // nếu không app nhận dragged mà không bao giờ nhận UP → kẹt drag.
        XCTAssertTrue(engine.isConsumedSecondary(secondary))
        _ = engine.handle(.buttonUp(secondary), settings: settings)
        XCTAssertFalse(engine.isConsumedSecondary(secondary))
    }

    func testScrollBelowStepThresholdIsConsumedWhenLayerIsArmed() {
        let engine = MappingEngine()
        let settings = scrollSettings(threshold: 2)

        _ = engine.handle(.buttonDown(primary), settings: settings)

        // I1: scroll tick below threshold is consumed so original input is blocked, but action not yet fired
        let decision = engine.handle(.scroll(.up), settings: settings)
        XCTAssertEqual(decision, .consumeButtonAction(blockOriginalInput: true))
        XCTAssertTrue(engine.executedActions.isEmpty)
    }

    func testScrollSecondaryStepThresholdAndRepeatIntervalWithInjectedClock() {
        let clock = ControlledClock()
        let engine = MappingEngine(clock: clock)
        let settings = scrollSettings(threshold: 3, repeatIntervalMS: 100)

        _ = engine.handle(.buttonDown(primary), settings: settings)

        // Steps 1 & 2 are below threshold (3) -> consume without executing
        XCTAssertEqual(engine.handle(.scroll(.up), settings: settings), .consumeButtonAction(blockOriginalInput: true))
        XCTAssertEqual(engine.handle(.scroll(.up), settings: settings), .consumeButtonAction(blockOriginalInput: true))
        XCTAssertTrue(engine.executedActions.isEmpty)

        // Step 3 reaches threshold -> executes action
        XCTAssertEqual(
            engine.handle(.scroll(.up), settings: settings),
            .executeAction(action, blockOriginalInput: true)
        )
        XCTAssertEqual(engine.executedActions, [action])

        // Advance by 50ms (< 100ms repeat interval)
        clock.advance(by: 0.05)

        // Accumulate steps again: step 1, step 2 consume
        XCTAssertEqual(engine.handle(.scroll(.up), settings: settings), .consumeButtonAction(blockOriginalInput: true))
        XCTAssertEqual(engine.handle(.scroll(.up), settings: settings), .consumeButtonAction(blockOriginalInput: true))
        // Step 3 reaches threshold, but repeat interval (100ms) has not elapsed (only 50ms passed) -> consumed
        XCTAssertEqual(engine.handle(.scroll(.up), settings: settings), .consumeButtonAction(blockOriginalInput: true))
        XCTAssertEqual(engine.executedActions.count, 1)

        // Advance past repeat interval (+60ms, total 110ms > 100ms)
        clock.advance(by: 0.06)

        // Next scroll tick triggers execution since steps >= threshold and interval elapsed
        XCTAssertEqual(
            engine.handle(.scroll(.up), settings: settings),
            .executeAction(action, blockOriginalInput: true)
        )
        XCTAssertEqual(engine.executedActions.count, 2)
    }

    func testScrollSecondaryBlockOriginalInputFlag() {
        let clock = ControlledClock()
        let engine = MappingEngine(clock: clock)

        // blockOriginalInput: false
        let unblockedSettings = scrollSettings(blockOriginalInput: false, threshold: 2)
        _ = engine.handle(.buttonDown(primary), settings: unblockedSettings)
        XCTAssertEqual(
            engine.handle(.scroll(.up), settings: unblockedSettings),
            .consumeButtonAction(blockOriginalInput: false)
        )
        XCTAssertEqual(
            engine.handle(.scroll(.up), settings: unblockedSettings),
            .executeAction(action, blockOriginalInput: false)
        )

        // Reset and test blockOriginalInput: true
        engine.reset()
        let blockedSettings = scrollSettings(blockOriginalInput: true, threshold: 2)
        _ = engine.handle(.buttonDown(primary), settings: blockedSettings)
        XCTAssertEqual(
            engine.handle(.scroll(.up), settings: blockedSettings),
            .consumeButtonAction(blockOriginalInput: true)
        )
        XCTAssertEqual(
            engine.handle(.scroll(.up), settings: blockedSettings),
            .executeAction(action, blockOriginalInput: true)
        )
    }

    func testScrollWithoutArmedLayerPassesThrough() {
        let engine = MappingEngine()
        let settings = scrollSettings(threshold: 2)

        XCTAssertEqual(engine.handle(.scroll(.up), settings: settings), .passThrough)
        XCTAssertTrue(engine.executedActions.isEmpty)
    }

    private func settings(blockOriginalInput: Bool = true) -> HoldComboSettings {
        HoldComboSettings(
            layers: [
                HoldLayer(
                    primaryButton: primary,
                    enabled: true,
                    secondaryMappings: [
                        SecondaryMapping(
                            secondary: .button(secondary),
                            enabled: true,
                            action: action
                        )
                    ]
                )
            ],
            blockOriginalSecondaryInput: blockOriginalInput
        )
    }

    private func scrollSettings(
        direction: ScrollDirection = .up,
        blockOriginalInput: Bool = true,
        threshold: Int = 2,
        repeatIntervalMS: Int = 100
    ) -> HoldComboSettings {
        HoldComboSettings(
            layers: [
                HoldLayer(
                    primaryButton: primary,
                    enabled: true,
                    secondaryMappings: [
                        SecondaryMapping(
                            secondary: .scroll(direction),
                            enabled: true,
                            action: action
                        )
                    ]
                )
            ],
            blockOriginalSecondaryInput: blockOriginalInput,
            timing: HoldComboTiming(
                scrollStepThreshold: threshold,
                scrollRepeatIntervalMS: repeatIntervalMS
            )
        )
    }
}

private final class ControlledClock: Clock, @unchecked Sendable {
    private var currentDate: Date
    private let lock = NSLock()

    init(startDate: Date = Date(timeIntervalSince1970: 1000)) {
        self.currentDate = startDate
    }

    func now() -> Date {
        lock.lock(); defer { lock.unlock() }
        return currentDate
    }

    func advance(by seconds: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        currentDate = currentDate.addingTimeInterval(seconds)
    }
}
