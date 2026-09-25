@testable import MacMouseCore
import XCTest

/// Khóa các invariant của `Sources/MacMouseCore/STATE_MACHINE.md`.
/// Mỗi test = một quy tắc bất biến của FSM. Sửa constant mà fail test này nghĩa là
/// đang phá nguyên tắc đã chốt — phải sửa STATE_MACHINE.md + lý do trong cùng commit.
final class StateMachineInvariantsTests: XCTestCase {
    // I2: Replay phải tách UP khỏi DOWN. Giá trị 0 nghĩa là atomic (điều cấm — menu zombie).
    func testNativeClickUpSplitDelayNeverAtomic() {
        XCTAssertEqual(TapMouseConstants.nativeClickUpSplitDelay, 0.04, accuracy: 0.0001)
        XCTAssertGreaterThan(
            TapMouseConstants.nativeClickUpSplitDelay, 0,
            "Replay down+up atomic làm NSMenu tracking thoát ngay → menu zombie"
        )
    }

    // I3: Ngưỡng drag thật ≥ 10pt và phải lớn hơn vùng chống nhiễu bounce (4pt),
    // nếu không rung tay bounce sẽ luôn vượt ngưỡng drag → menu mở nhầm khi định combo.
    func testDragActivationDistanceThreshold() {
        XCTAssertEqual(TapMouseConstants.dragActivationDistance, 10.0)
        XCTAssertGreaterThan(
            TapMouseConstants.dragActivationDistance,
            TapMouseConstants.maximumBounceDistance,
            "Ngưỡng drag phải > vùng bounce, không thì tách bạch combo/menu mất ý nghĩa"
        )
    }

    // I2: Timestamp lệch pha giữa native down và up (được cộng khi post UP hoãn).
    func testNativeClickTimestampOffsetNonZero() {
        XCTAssertGreaterThan(TapMouseConstants.nativeClickTimestampOffset, 0)
    }

    // I4: Chống nhiễu bounce — vùng 4pt quanh điểm DOWN, grace 30ms (0 = tắt filter).
    func testBounceFilterConstants() {
        XCTAssertEqual(TapMouseConstants.maximumBounceDistance, 4.0)
        XCTAssertEqual(TapMouseConstants.bounceGracePeriod, 0.03, accuracy: 0.0001)
    }

    // I9: Primary hold watchdog timeout an toàn cho drag
    func testPrimaryHoldWatchdogTimeout() {
        XCTAssertEqual(TapMouseConstants.primaryHoldWatchdogTimeout, 4.0)
    }
}
