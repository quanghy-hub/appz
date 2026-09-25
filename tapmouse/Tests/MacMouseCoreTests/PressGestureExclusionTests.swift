@testable import MacMouseCore
import XCTest

/// Khóa I1 (một cú = một kết quả) + I5 (UP trong HOLD) của STATE_MACHINE.md
/// bằng truth table đầy đủ — sửa điều kiện chặn trong EventTapController mà
/// không sửa hàm Core này sẽ bị test bắt.
final class PressGestureExclusionTests: XCTestCase {
    private func blocks(
        _ incoming: PressGestureExclusion.Incoming,
        drag: Bool = false,
        combo: Bool = false,
        longHold: Bool = false
    ) -> Bool {
        PressGestureExclusion.blocks(
            incoming: incoming,
            dragForwarded: drag,
            comboConsumed: combo,
            longHoldFired: longHold
        )
    }

    /// I1 — khi CHƯA có claim nào: không gesture nào bị chặn.
    func testNoClaimsNothingBlocked() {
        for incoming: PressGestureExclusion.Incoming in [.drag, .combo, .longHold] {
            XCTAssertFalse(blocks(incoming), "\(incoming) khi chưa ai chiếm phải đi qua")
        }
    }

    /// I1 — mỗi gesture bị chặn đúng bởi 2 loại còn lại, không tự chặn mình.
    func testDragBlockedByComboOrLongHold() {
        XCTAssertTrue(blocks(.drag, combo: true), "combo đã chiếm → drag bị chặn")
        XCTAssertTrue(blocks(.drag, longHold: true), "longHold đã chiếm → drag bị chặn")
        XCTAssertFalse(blocks(.drag, drag: true), "drag tự claim không tự chặn")
        XCTAssertTrue(blocks(.drag, combo: true, longHold: true))
    }

    func testComboBlockedByDragOrLongHold() {
        XCTAssertTrue(blocks(.combo, drag: true), "native down đã post → combo bị chặn")
        XCTAssertTrue(blocks(.combo, longHold: true), "longHold đã chiếm → combo bị chặn")
        XCTAssertFalse(blocks(.combo, combo: true), "combo tự claim không tự chặn")
        XCTAssertTrue(blocks(.combo, drag: true, longHold: true))
    }

    func testLongHoldBlockedByDragOrCombo() {
        XCTAssertTrue(blocks(.longHold, drag: true), "native down đã post → longHold bị chặn")
        XCTAssertTrue(blocks(.longHold, combo: true), "combo đã chiếm → longHold bị chặn")
        XCTAssertFalse(blocks(.longHold, longHold: true), "longHold tự claim không tự chặn")
        XCTAssertTrue(blocks(.longHold, drag: true, combo: true))
    }

    /// Truth table đủ 3 incoming × 8 tổ hợp claim — không được có ô lệch.
    func testFullTruthTable() {
        for drag in [false, true] {
            for combo in [false, true] {
                for longHold in [false, true] {
                    let others: (drag: Bool, combo: Bool, longHold: Bool) = (drag, combo, longHold)
                    XCTAssertEqual(
                        blocks(.drag, drag: drag, combo: combo, longHold: longHold),
                        others.combo || others.longHold,
                        "drag| drag=\(drag) combo=\(combo) lh=\(longHold)"
                    )
                    XCTAssertEqual(
                        blocks(.combo, drag: drag, combo: combo, longHold: longHold),
                        others.drag || others.longHold,
                        "combo| drag=\(drag) combo=\(combo) lh=\(longHold)"
                    )
                    XCTAssertEqual(
                        blocks(.longHold, drag: drag, combo: combo, longHold: longHold),
                        others.drag || others.combo,
                        "longHold| drag=\(drag) combo=\(combo) lh=\(longHold)"
                    )
                }
            }
        }
    }

    /// I5 — UP trong HOLD: Long Hold đã chạy → đóng không replay; chưa → click thường.
    func testHoldUpResolution() {
        XCTAssertEqual(
            PressGestureExclusion.resolutionAfterHoldUp(longHoldFired: true),
            .closeWithoutReplay
        )
        XCTAssertEqual(
            PressGestureExclusion.resolutionAfterHoldUp(longHoldFired: false),
            .normalClick
        )
    }
}
