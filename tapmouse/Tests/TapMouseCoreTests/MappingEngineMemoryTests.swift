@testable import TapMouseCore
import XCTest

/// Kiểm tra giới hạn kích thước của `executedActions` (B4).
/// `_executedActions` trước đây không bị giới hạn → phình vô hạn trong production.
/// Sau fix: ring buffer tối đa 64 phần tử → `executedActions.count <= 64` bất kể số lần fire.
final class MappingEngineMemoryTests: XCTestCase {
    private let primary = MouseButton.button3
    private let secondary = MouseButton.right
    private let action = UserAction.catalogAction(actionId: "mem_test_action")

    // MARK: - B4: executedActions bị giới hạn ở 64 phần tử

    /// Chạy 10_000 combo button action → executedActions.count <= 64.
    func testB4_ExecutedActionsCapAt64ForButtonCombo() {
        let engine = MappingEngine()
        let settings = buttonSettings()

        engine.handle(.buttonDown(primary), settings: settings)

        for iteration in 0 ..< 10000 {
            // Mỗi vòng: secondary down → UP → reset secondary để có thể fire lại
            engine.handle(.buttonDown(secondary), settings: settings)
            engine.handle(.buttonUp(secondary), settings: settings)
            // Thêm primary up/down để không bị kẹt consumed state
            if iteration % 10 == 9 {
                engine.handle(.buttonUp(primary), settings: settings)
                engine.handle(.buttonDown(primary), settings: settings)
            }
        }

        XCTAssertLessThanOrEqual(
            engine.executedActions.count, 64,
            "B4: executedActions phải bị giới hạn ≤ 64 phần tử (ring buffer)"
        )
    }

    /// Chạy 10_000 scroll combo action → executedActions.count <= 64.
    func testB4_ExecutedActionsCapAt64ForScrollCombo() {
        let clock = FixedAdvanceClock()
        let engine = MappingEngine(clock: clock)
        let settings = scrollSettings(threshold: 1, repeatIntervalMS: 0)

        engine.handle(.buttonDown(primary), settings: settings)

        for _ in 0 ..< 10000 {
            clock.advance(by: 1.0) // đảm bảo repeat interval luôn pass
            engine.handle(.scroll(.up), settings: settings)
        }

        XCTAssertLessThanOrEqual(
            engine.executedActions.count, 64,
            "B4: executedActions phải bị giới hạn ≤ 64 phần tử cho scroll combo"
        )
    }

    /// Sau reset() buffer được xoá hoàn toàn.
    func testB4_ResetClearsBuffer() {
        let clock = FixedAdvanceClock()
        let engine = MappingEngine(clock: clock)
        let settings = scrollSettings(threshold: 1, repeatIntervalMS: 0)

        engine.handle(.buttonDown(primary), settings: settings)
        for _ in 0 ..< 100 {
            clock.advance(by: 1.0)
            engine.handle(.scroll(.up), settings: settings)
        }

        engine.reset()
        XCTAssertTrue(engine.executedActions.isEmpty, "B4: reset phải xoá buffer")
    }

    /// Các phần tử cuối cùng là phần tử được thêm gần nhất (ring buffer giữ tail).
    func testB4_BufferKeepsMostRecentActions() {
        let clock = FixedAdvanceClock()
        let engine = MappingEngine(clock: clock)
        let settings = scrollSettings(threshold: 1, repeatIntervalMS: 0)

        engine.handle(.buttonDown(primary), settings: settings)

        // Chạy 100 lần — ring buffer chỉ giữ 64 cuối
        for _ in 0 ..< 100 {
            clock.advance(by: 1.0)
            engine.handle(.scroll(.up), settings: settings)
        }

        let recorded = engine.executedActions
        XCTAssertEqual(recorded.count, 64)
        // Tất cả phần tử đều là action đúng
        XCTAssertTrue(recorded.allSatisfy { $0 == action }, "B4: ring buffer chỉ chứa action đúng")
    }

    // MARK: - Helpers

    private func buttonSettings() -> HoldComboSettings {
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
            blockOriginalSecondaryInput: true
        )
    }

    private func scrollSettings(threshold: Int = 2, repeatIntervalMS: Int = 100) -> HoldComboSettings {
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
            timing: HoldComboTiming(
                scrollStepThreshold: threshold,
                scrollRepeatIntervalMS: repeatIntervalMS
            )
        )
    }
}

/// Clock tiến theo lời gọi advance(by:); dùng trong test.
private final class FixedAdvanceClock: Clock, @unchecked Sendable {
    private var currentDate = Date(timeIntervalSince1970: 1000)
    private let lock = NSLock()

    func now() -> Date {
        lock.withLock { currentDate }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock { currentDate = currentDate.addingTimeInterval(seconds) }
    }
}
