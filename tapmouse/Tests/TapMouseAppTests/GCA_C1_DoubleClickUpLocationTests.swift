import CoreGraphics
import Foundation
import TapMouseCore
import XCTest

// MARK: - GCA C1: double click fallback UP must use click 2's UP location

/// C1: khi double armed nhưng không có double action, và không có single action,
/// fallback về single resolution dùng UP của lần nhấn thứ hai, không phải lần đầu.
/// session.nativeUpEvent phải được xóa khi chuyển sang .secondClick để
/// runSingleResolution dùng fallbackUpEvent (UP lần 2) thay vì UP lần 1.
final class GCAC1DoubleClickUpLocationTests: XCTestCase {
    private var scheduler: ManualScheduler!
    private var poster: CapturingEventPoster!
    private var runner: ETStubActionRunner!

    override func setUp() {
        super.setUp()
        scheduler = ManualScheduler()
        poster = CapturingEventPoster()
        runner = ETStubActionRunner()
    }

    // C1: FAIL before fix, PASS after fix.
    // double armed (no action), no single action → fallback native click.
    // click 1 at pt1, click 2's UP at pt2: replayed UP must carry pt2.
    func testC1_doubleArmedNoAction_replayedUpCarriesClick2Location() throws {
        // Double enabled + no action (isDoubleArmed=true, activeAction(double)=nil)
        // No single action either → fallback posts native click
        // anchor longHold so handles() = true for the button to stay in session path
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        let buttonSettings = makeButtonSettings(
            button: .right,
            singleEnabled: false,
            doubleEnabled: true,
            doubleAction: nil, // .noAction → activeAction == nil
            doubleClickWindowMS: 300
        )
        let ctrl = makeController(
            holdSettings: holdSettings,
            buttonSettings: buttonSettings,
            sessionScheduler: scheduler,
            poster: poster,
            runner: runner
        )

        let pt1 = CGPoint(x: 100, y: 100)
        let pt2 = CGPoint(x: 150, y: 180) // click 2 vị trí khác biệt rõ ràng

        // --- Lần nhấn 1: DOWN + UP nhanh (< t1) ---
        let down1 = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: pt1))
        ctrl.handleForTesting(type: .rightMouseDown, event: down1)

        let up1 = try XCTUnwrap(makeMouseUp(.rightMouseUp, at: pt1))
        ctrl.handleForTesting(type: .rightMouseUp, event: up1)
        etDrainMainQueue()

        // Session phải vào clickPending
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .clickPending,
                       "C1: session phải vào .clickPending sau UP1")

        // --- Lần nhấn 2: DOWN < t2 ---
        let down2 = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: pt2))
        ctrl.handleForTesting(type: .rightMouseDown, event: down2)

        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .secondClick,
                       "C1: session phải vào .secondClick sau DOWN2")

        // --- UP2 ở pt2 (double armed, no action → fallback single → replay native) ---
        let up2 = try XCTUnwrap(makeMouseUp(.rightMouseUp, at: pt2))
        ctrl.handleForTesting(type: .rightMouseUp, event: up2)
        etDrainMainQueue()

        // Session phải đóng
        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "C1: session phải đóng sau UP2 fallback")

        // Kiểm tra không có action nào được chạy (no single/double action)
        XCTAssertEqual(runner.ran.count, 0, "C1: không có action nào khi noAction fallback")

        // DOWN replay phải được post ngay (native click)
        let replayDowns = poster.posted.filter { $0.type == .rightMouseDown }
        XCTAssertFalse(replayDowns.isEmpty, "C1: native DOWN phải được replay")

        // Advance replay scheduler để UP được post
        scheduler.advance(by: TapMouseConstants.nativeClickUpSplitDelay + 0.001)

        let replayUps = poster.posted.filter { $0.type == .rightMouseUp }
        XCTAssertFalse(replayUps.isEmpty, "C1: native UP phải được replay sau split delay")

        // UP được post: location phải là pt2 (click 2's location)
        // postNativeClickTransaction sets up.location = upLocation where upLocation = up.location
        // so the UP event's location should match pt2
        guard let replayUp = replayUps.first else {
            XCTFail("C1: không tìm thấy replay UP")
            return
        }
        XCTAssertEqual(
            replayUp.location.x, pt2.x, accuracy: 1.0,
            "C1: replay UP.x phải là pt2.x (\(pt2.x)), không phải pt1.x (\(pt1.x))"
        )
        XCTAssertEqual(
            replayUp.location.y, pt2.y, accuracy: 1.0,
            "C1: replay UP.y phải là pt2.y (\(pt2.y)), không phải pt1.y (\(pt1.y))"
        )
    }
}
