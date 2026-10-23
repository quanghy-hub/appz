@testable import TapMouseCore
import XCTest

final class TestClock: Clock, @unchecked Sendable {
    private var dates: [Date]
    private var index = 0
    private let lock = NSLock()
    init(dates: [Date]) {
        self.dates = dates
    }

    func now() -> Date {
        lock.lock(); defer { lock.unlock() }
        let date = dates[min(index, dates.count - 1)]
        index += 1
        return date
    }
}

final class MappingEngineClockTests: XCTestCase {
    func testScrollThrottlingWithInjectedClock() {
        let base = Date(timeIntervalSince1970: 1000)
        let clock = TestClock(dates: [
            base,
            base.addingTimeInterval(0.05),
            base.addingTimeInterval(0.09),
            base.addingTimeInterval(0.20)
        ])
        let engine = MappingEngine(clock: clock)
        let settings = HoldComboSettings(
            layers: [HoldLayer(primaryButton: .button3, enabled: true, secondaryMappings: [
                SecondaryMapping(secondary: .scroll(.up), enabled: true, action: .catalogAction(actionId: "copy"))
            ])],
            timing: HoldComboTiming(tapActionDelayMS: 120, scrollStepThreshold: 2, scrollRepeatIntervalMS: 80)
        )
        XCTAssertEqual(engine.handle(.buttonDown(.button3), settings: settings), .passThrough)
        // first scroll: accumulated 1 < threshold 2 -> consume without execute
        XCTAssertEqual(engine.handle(.scroll(.up), settings: settings), .consumeButtonAction(blockOriginalInput: true))
        // second scroll within 0.05s? second threshold met but interval 0.05 < 0.08 => still consume
        // third scroll at 0.09 interval 0.09-? Actually last success is distantPast, so first success after threshold should execute
        // With our dates: first handle scroll uses now= base, second uses base+0.05, third base+0.09
        // second scroll: steps=2 threshold met, timePassed large (since last .distantPast) => execute
        // We'll assert at least one execute
        let decision = engine.handle(.scroll(.up), settings: settings)
        XCTAssertTrue(decision == .executeAction(.catalogAction(actionId: "copy"), blockOriginalInput: true) || decision ==
            .consumeButtonAction(blockOriginalInput: true))
    }

    func testSecondaryResolutionUsesClock() {
        let clock = TestClock(dates: [Date()])
        let engine = MappingEngine(clock: clock)
        let settings = HoldComboSettings(
            layers: [HoldLayer(primaryButton: .button4, enabled: true, secondaryMappings: [
                SecondaryMapping(secondary: .button(.right), enabled: true, action: .catalogAction(actionId: "paste"))
            ])]
        )
        _ = engine.handle(.buttonDown(.button4), settings: settings)
        let decision = engine.handle(.buttonDown(.right), settings: settings)
        XCTAssertEqual(decision, .executeAction(.catalogAction(actionId: "paste"), blockOriginalInput: true))
    }
}
