@testable import TapMouseCore
import XCTest

/// Khóa I12 của STATE_MACHINE.md: DOWN/dragged/UP của một cú bấm cùng số phận ở phía app.
/// Hai kịch bản đầu lấy từ tapmouse.log thật — đều là cú bấm một nửa sau khi FSM đổi nhánh.
final class PressLedgerTests: XCTestCase {
    /// tapmouse.log 2026-10-23T14:19:10: B4 đang drag native → combo B3 bị chặn, DOWN B3 chạy native;
    /// UP B3 rơi vào recognizer (`no-session handled=true`) và bị nuốt → app kẹt B3 → dính chuột.
    func testDownReachedAppSoSwallowedUpIsForcedThrough() {
        var ledger = PressLedger()
        XCTAssertEqual(ledger.resolve(.down, button: .button3, fsmPasses: true), .keep)
        XCTAssertEqual(ledger.resolve(.up, button: .button3, fsmPasses: false), .forcePass)
    }

    /// tapmouse.log (76 lần): giữ phải + click trái → combo nuốt DOWN trái; nhả phải TRƯỚC trái
    /// nên UP trái thành `no-session handled=false` và lọt xuống app kèm dragged mồ côi.
    func testDownSwallowedSoLeakedDraggedAndUpAreForcedOut() {
        var ledger = PressLedger()
        XCTAssertEqual(ledger.resolve(.down, button: .left, fsmPasses: false), .keep)
        XCTAssertEqual(ledger.resolve(.dragged, button: .left, fsmPasses: true), .forceSwallow)
        XCTAssertEqual(ledger.resolve(.up, button: .left, fsmPasses: true), .forceSwallow)
    }

    /// NativeLookUpSuppressor: pressure ≥3 ngón đến giữa cú bấm đã tới app → không được nuốt
    /// dragged (kéo không ăn) hay UP (dính chuột) của nó.
    func testDraggedOfDeliveredDownIsForcedThrough() {
        var ledger = PressLedger()
        _ = ledger.resolve(.down, button: .left, fsmPasses: true)
        XCTAssertEqual(ledger.resolve(.dragged, button: .left, fsmPasses: false), .forcePass)
        XCTAssertEqual(ledger.resolve(.up, button: .left, fsmPasses: false), .forcePass)
    }

    func testWholePressDeliveredOrWithheldKeepsFsmDecisions() {
        var ledger = PressLedger()
        XCTAssertEqual(ledger.resolve(.down, button: .left, fsmPasses: true), .keep)
        XCTAssertEqual(ledger.resolve(.dragged, button: .left, fsmPasses: true), .keep)
        XCTAssertEqual(ledger.resolve(.up, button: .left, fsmPasses: true), .keep)

        XCTAssertEqual(ledger.resolve(.down, button: .right, fsmPasses: false), .keep)
        XCTAssertEqual(ledger.resolve(.dragged, button: .right, fsmPasses: false), .keep)
        XCTAssertEqual(ledger.resolve(.up, button: .right, fsmPasses: false), .keep)
    }

    /// Session: DOWN bị giữ, UP nuốt rồi replay DOWN+UP tổng hợp → không ép gì, cú sau độc lập.
    func testSessionReplayIsTrackedThroughSyntheticEvents() {
        var ledger = PressLedger()
        _ = ledger.resolve(.down, button: .right, fsmPasses: false)
        XCTAssertEqual(ledger.resolve(.up, button: .right, fsmPasses: false), .keep)
        ledger.recordSynthetic(.down, button: .right)
        XCTAssertTrue(ledger.buttonsHoldingDown.contains(.right))
        ledger.recordSynthetic(.up, button: .right)
        XCTAssertFalse(ledger.buttonsHoldingDown.contains(.right))
        XCTAssertEqual(ledger.resolve(.down, button: .right, fsmPasses: false), .keep)
        XCTAssertEqual(ledger.resolve(.up, button: .right, fsmPasses: false), .keep)
    }

    /// Drag qua ngưỡng: dưới ngưỡng dragged bị nuốt, post native DOWN rồi dragged/UP thật đi qua.
    func testDragForwardedAfterNativeDownPosted() {
        var ledger = PressLedger()
        _ = ledger.resolve(.down, button: .right, fsmPasses: false)
        XCTAssertEqual(ledger.resolve(.dragged, button: .right, fsmPasses: false), .keep)
        ledger.recordSynthetic(.down, button: .right)
        XCTAssertEqual(ledger.resolve(.dragged, button: .right, fsmPasses: true), .keep)
        XCTAssertEqual(ledger.resolve(.up, button: .right, fsmPasses: true), .keep)
    }

    /// DOWN không qua tap (tap tắt, mất quyền, reset) → không biết app giữ gì → không bao giờ ép,
    /// vì nuốt nhầm một UP app cần còn tệ hơn để lọt một UP thừa.
    func testUnknownPressIsNeverForced() {
        var ledger = PressLedger()
        for fsmPasses in [true, false] {
            XCTAssertEqual(ledger.resolve(.dragged, button: .middle, fsmPasses: fsmPasses), .keep)
            XCTAssertEqual(ledger.resolve(.up, button: .middle, fsmPasses: fsmPasses), .keep)
        }
        _ = ledger.resolve(.down, button: .middle, fsmPasses: false)
        ledger.reset()
        XCTAssertEqual(ledger.resolve(.up, button: .middle, fsmPasses: true), .keep)
    }

    /// DOWN bị nuốt khi app còn giữ DOWN trước (UP replay hoãn 40ms chưa tới) vẫn coi là đang giữ.
    func testSwallowedDownDoesNotHideAHeldDelivery() {
        var ledger = PressLedger()
        ledger.recordSynthetic(.down, button: .right)
        _ = ledger.resolve(.down, button: .right, fsmPasses: false)
        XCTAssertTrue(ledger.buttonsHoldingDown.contains(.right))
    }

    func testButtonsAreIndependent() {
        var ledger = PressLedger()
        _ = ledger.resolve(.down, button: .left, fsmPasses: true)
        _ = ledger.resolve(.down, button: .button4, fsmPasses: false)
        XCTAssertEqual(ledger.resolve(.up, button: .button4, fsmPasses: true), .forceSwallow)
        XCTAssertEqual(ledger.resolve(.up, button: .left, fsmPasses: false), .forcePass)
    }

    /// Truth table đầy đủ: trạng thái DOWN × pha × quyết định FSM.
    func testTruthTable() {
        enum Prior { case none, delivered, withheld }
        let expected: [(Prior, PressLedger.Phase, Bool, PressLedger.Verdict)] = [
            (.none, .dragged, true, .keep), (.none, .dragged, false, .keep),
            (.none, .up, true, .keep), (.none, .up, false, .keep),
            (.delivered, .dragged, true, .keep), (.delivered, .dragged, false, .forcePass),
            (.delivered, .up, true, .keep), (.delivered, .up, false, .forcePass),
            (.withheld, .dragged, true, .forceSwallow), (.withheld, .dragged, false, .keep),
            (.withheld, .up, true, .forceSwallow), (.withheld, .up, false, .keep)
        ]
        for (prior, phase, fsmPasses, verdict) in expected {
            var ledger = PressLedger()
            switch prior {
            case .none: break
            case .delivered: _ = ledger.resolve(.down, button: .left, fsmPasses: true)
            case .withheld: _ = ledger.resolve(.down, button: .left, fsmPasses: false)
            }
            XCTAssertEqual(
                ledger.resolve(phase, button: .left, fsmPasses: fsmPasses),
                verdict,
                "DOWN \(prior), \(phase), FSM \(fsmPasses ? "pass" : "swallow")"
            )
        }
    }
}
