import Foundation
@testable import TapMouseCore
import XCTest

/// Khóa phần invariant của `STATE_MACHINE.md` mà **MappingEngine** là nơi quyết định:
/// I1 (một cú = một kết quả), I6/I7 (state có biên, không action sau khi expire),
/// I12 (no lost release: nút phụ bị chiếm DOWN thì UP của nó cũng bị chiếm).
final class MappingEngineInvariantTests: XCTestCase {
    private let primary = MouseButton.button3
    private let secondary = MouseButton.right
    private let action = UserAction.catalogAction(actionId: "invariant_action")

    // MARK: - I1 / I12: nút phụ bị combo chiếm thì UP của nó cũng bị chiếm

    /// Nhả primary trước nút phụ: app chưa từng nhận DOWN nút phụ nên UP của nó **không** được
    /// passThrough (cú bấm một nửa → app giữ nút mãi, chỉ Esc hủy).
    func testConsumedSecondaryUpStaysConsumedAfterPrimaryRelease() {
        let engine = MappingEngine()
        let settings = settings(blockOriginalInput: true)

        _ = engine.handle(.buttonDown(primary), settings: settings)
        XCTAssertEqual(
            engine.handle(.buttonDown(secondary), settings: settings),
            .executeAction(action, blockOriginalInput: true)
        )
        XCTAssertTrue(engine.isConsumedSecondary(secondary))

        XCTAssertEqual(engine.handle(.buttonUp(primary), settings: settings), .passThrough)
        XCTAssertNil(engine.activePrimaryButton)
        XCTAssertTrue(
            engine.isConsumedSecondary(secondary),
            "I12: UP nút phụ chưa tới thì entry phải còn, nếu không UP đó lọt xuống app"
        )
        XCTAssertEqual(
            engine.handle(.buttonUp(secondary), settings: settings),
            .consumeButtonAction(blockOriginalInput: true),
            "I12: DOWN bị nuốt → UP cũng phải bị nuốt"
        )
        XCTAssertFalse(engine.isConsumedSecondary(secondary))
        XCTAssertEqual(engine.executedActions, [action], "I1: một cú chỉ một action")
    }

    /// Nút phụ không khớp mapping nào (passThrough cả DOWN lẫn UP) không được giữ state.
    func testUnmappedSecondaryLeavesNoState() {
        let engine = MappingEngine()
        let settings = settings(blockOriginalInput: true)

        _ = engine.handle(.buttonDown(primary), settings: settings)
        XCTAssertEqual(engine.handle(.buttonDown(.middle), settings: settings), .passThrough)
        XCTAssertFalse(engine.isConsumedSecondary(.middle))
        XCTAssertEqual(engine.handle(.buttonUp(.middle), settings: settings), .passThrough)
    }

    /// DOWN lặp khi nút phụ còn giữ → consume, không bắn action lần hai (no double fire).
    func testRepeatedSecondaryDownNeverFiresTwice() {
        let engine = MappingEngine()
        let settings = settings(blockOriginalInput: true)

        _ = engine.handle(.buttonDown(primary), settings: settings)
        XCTAssertEqual(
            engine.handle(.buttonDown(secondary), settings: settings),
            .executeAction(action, blockOriginalInput: true)
        )
        for _ in 0 ..< 5 {
            XCTAssertEqual(
                engine.handle(.buttonDown(secondary), settings: settings),
                .consumeButtonAction(blockOriginalInput: true)
            )
        }
        XCTAssertEqual(engine.executedActions, [action], "I1: không double fire khi giữ nút phụ")
    }

    // MARK: - I6 / I7: state có biên + không action sau khi expire

    /// UP bị mất: sau `staleStateTimeout`, state primary **và** nút phụ bị chiếm được giải phóng,
    /// và không action nào chạy sau đó.
    func testStaleStateExpiresAndNeverFiresAgain() {
        let clock = MutableTestClock()
        let engine = MappingEngine(clock: clock, timeouts: MappingEngineTimeouts(staleStateTimeout: 30))
        let settings = settings(blockOriginalInput: true)

        _ = engine.handle(.buttonDown(primary), settings: settings)
        _ = engine.handle(.buttonDown(secondary), settings: settings)
        XCTAssertEqual(engine.executedActions.count, 1)

        clock.advance(by: 31)

        XCTAssertNil(engine.activePrimaryButton, "I6: state phải expire khi mất UP")
        XCTAssertFalse(engine.isConsumedSecondary(secondary))

        // Sau khi expire: scroll/nút phụ không kích hoạt combo nữa (no action after expiry).
        XCTAssertEqual(engine.handle(.buttonUp(secondary), settings: settings), .passThrough)
        XCTAssertEqual(engine.handle(.buttonDown(secondary), settings: settings), .passThrough)
        XCTAssertEqual(engine.handle(.scroll(.up), settings: scrollSettings()), .passThrough)
        XCTAssertEqual(engine.executedActions.count, 1, "I6: không action nào sau khi state expire")
        XCTAssertEqual(engine.trackedStateCount, 0, "State phải rỗng sau expire")
    }

    /// State có trần cứng: chạy nhiều cú bấm/scroll liên tiếp không làm state phình ra.
    func testStateStaysBoundedAcrossManyPresses() {
        let clock = MutableTestClock()
        let engine = MappingEngine(clock: clock)
        let settings = combinedSettings()

        for iteration in 0 ..< 500 {
            _ = engine.handle(.buttonDown(primary), settings: settings)
            _ = engine.handle(.buttonDown(secondary), settings: settings)
            _ = engine.handle(.scroll(.up), settings: settings)
            _ = engine.handle(.scroll(.down), settings: settings)
            if iteration.isMultiple(of: 3) {
                _ = engine.handle(.buttonUp(secondary), settings: settings)
            }
            if iteration.isMultiple(of: 2) {
                _ = engine.handle(.buttonUp(primary), settings: settings)
            }
            XCTAssertLessThanOrEqual(
                engine.trackedStateCount, 8,
                "I6/B4: state phải có biên (1 primary + 4 nút phụ + 2 scroll + 1 cửa sổ)"
            )
        }

        engine.reset()
        XCTAssertEqual(engine.trackedStateCount, 0, "reset phải xoá sạch state")
    }

    /// Reset khi đang giữ: không còn cú bấm nào được nhớ → event sau đi native (I10 phía Core).
    func testResetDuringPressForgetsEverything() {
        let engine = MappingEngine()
        let settings = settings(blockOriginalInput: true)

        _ = engine.handle(.buttonDown(primary), settings: settings)
        _ = engine.handle(.buttonDown(secondary), settings: settings)

        engine.reset()

        XCTAssertNil(engine.activePrimaryButton)
        XCTAssertFalse(engine.isConsumedSecondary(secondary))
        XCTAssertEqual(engine.handle(.buttonUp(primary), settings: settings), .passThrough)
        XCTAssertEqual(engine.handle(.buttonUp(secondary), settings: settings), .passThrough)
        XCTAssertEqual(engine.trackedStateCount, 0)
    }

    // MARK: - Helpers

    private func settings(blockOriginalInput: Bool) -> HoldComboSettings {
        HoldComboSettings(
            layers: [
                HoldLayer(
                    primaryButton: primary,
                    enabled: true,
                    secondaryMappings: [
                        SecondaryMapping(secondary: .button(secondary), enabled: true, action: action)
                    ]
                )
            ],
            blockOriginalSecondaryInput: blockOriginalInput
        )
    }

    private func combinedSettings() -> HoldComboSettings {
        HoldComboSettings(
            layers: [
                HoldLayer(
                    primaryButton: primary,
                    enabled: true,
                    secondaryMappings: [
                        SecondaryMapping(secondary: .button(secondary), enabled: true, action: action),
                        SecondaryMapping(secondary: .scroll(.up), enabled: true, action: action),
                        SecondaryMapping(secondary: .scroll(.down), enabled: true, action: action)
                    ]
                )
            ],
            blockOriginalSecondaryInput: true,
            timing: HoldComboTiming(scrollStepThreshold: 1, scrollRepeatIntervalMS: 20)
        )
    }

    private func scrollSettings() -> HoldComboSettings {
        HoldComboSettings(
            layers: [
                HoldLayer(
                    primaryButton: primary,
                    enabled: true,
                    secondaryMappings: [
                        SecondaryMapping(secondary: .scroll(.up), enabled: true, action: action)
                    ]
                )
            ],
            blockOriginalSecondaryInput: true,
            timing: HoldComboTiming(scrollStepThreshold: 1, scrollRepeatIntervalMS: 20)
        )
    }
}

/// Clock điều khiển được cho test expire (không sleep).
final class MutableTestClock: Clock, @unchecked Sendable {
    private var currentDate: Date
    private let lock = NSLock()

    init(startDate: Date = Date(timeIntervalSince1970: 1000)) {
        currentDate = startDate
    }

    func now() -> Date {
        lock.withLock { currentDate }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock { currentDate = currentDate.addingTimeInterval(seconds) }
    }
}
