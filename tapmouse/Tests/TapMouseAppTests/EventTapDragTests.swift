import CoreGraphics
import TapMouseCore
import XCTest

// MARK: - I3: Drag only after 10pt; I6: drag forwarded → events pass native

/// Tests cho drag path: ngưỡng 10pt, drag forwarded, session cleanup.
final class EventTapDragTests: XCTestCase {
    /// Vị trí gốc cho các sự kiện
    private let origin = CGPoint(x: 200, y: 200)

    private func makeHoldCtrl(sessionScheduler: ManualScheduler, poster: CapturingEventPoster) -> EventTapController {
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        return makeController(holdSettings: holdSettings, sessionScheduler: sessionScheduler, poster: poster)
    }

    // MARK: I3: Below threshold drag is swallowed

    func testI3_dragBelowThresholdSwallowed() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeHoldCtrl(sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.right])

        // Di chuyển 5pt (dưới ngưỡng 10pt) → drag sẽ bị nuốt
        let nearPt = CGPoint(x: origin.x + 5, y: origin.y)
        let drag = try XCTUnwrap(makeMouseDrag(.rightMouseDragged, at: nearPt))
        let consumed = ctrl.handleForTesting(type: .rightMouseDragged, event: drag)
        XCTAssertTrue(consumed, "I3: drag < 10pt phải bị nuốt (swallowed)")
        XCTAssertFalse(ctrl.sessionCoordinator.activeSessions[.right]?.dragForwarded == true, "dragForwarded phải false dưới ngưỡng")
    }

    func testI3_dragAtThresholdActivatesDrag() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeHoldCtrl(sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // Di chuyển đúng 10pt → phải công nhận drag
        let farPt = CGPoint(x: origin.x + 10, y: origin.y)
        let drag = try XCTUnwrap(makeMouseDrag(.rightMouseDragged, at: farPt))
        let consumed = ctrl.handleForTesting(type: .rightMouseDragged, event: drag)
        XCTAssertFalse(consumed, "I3: drag đúng ngưỡng 10pt phải pass native")
        XCTAssertTrue(ctrl.sessionCoordinator.activeSessions[.right]?.dragForwarded == true, "dragForwarded phải true")
    }

    func testI3_dragAboveThresholdActivatesDragForwarded() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeHoldCtrl(sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // Di chuyển 15pt → vượt ngưỡng → dragForwarded = true
        let farPt = CGPoint(x: origin.x + 15, y: origin.y)
        let drag = try XCTUnwrap(makeMouseDrag(.rightMouseDragged, at: farPt))
        ctrl.handleForTesting(type: .rightMouseDragged, event: drag)

        // dragForwarded = true chứng minh native DOWN đã được post (và drag đã vượt ngưỡng)
        XCTAssertTrue(
            ctrl.sessionCoordinator.activeSessions[.right]?.dragForwarded == true,
            "I3: dragForwarded phải true khi drag vượt 10pt"
        )
        XCTAssertTrue(
            ctrl.sessionCoordinator.activeSessions[.right]?.didDrag == true,
            "I3: didDrag phải true khi drag vượt 10pt"
        )
    }

    // MARK: I6: After native down posted, drag events pass through

    func testI6_dragEventsPassNativeAfterDragForwarded() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeHoldCtrl(sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // Vượt ngưỡng → dragForwarded = true
        let farPt = CGPoint(x: origin.x + 20, y: origin.y)
        let drag1 = try XCTUnwrap(makeMouseDrag(.rightMouseDragged, at: farPt))
        ctrl.handleForTesting(type: .rightMouseDragged, event: drag1)

        // Drag tiếp theo → phải pass native (I6)
        let farPt2 = CGPoint(x: origin.x + 25, y: origin.y)
        let drag2 = try XCTUnwrap(makeMouseDrag(.rightMouseDragged, at: farPt2))
        let consumed = ctrl.handleForTesting(type: .rightMouseDragged, event: drag2)
        XCTAssertFalse(consumed, "I6: drag tiếp theo sau dragForwarded phải pass native")
    }

    func testI6_upAfterDragForwardedPassesThroughAndClosesSession() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeHoldCtrl(sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        let farPt = CGPoint(x: origin.x + 15, y: origin.y)
        let drag = try XCTUnwrap(makeMouseDrag(.rightMouseDragged, at: farPt))
        ctrl.handleForTesting(type: .rightMouseDragged, event: drag)
        XCTAssertTrue(ctrl.sessionCoordinator.activeSessions[.right]?.dragForwarded == true)

        // UP sau drag → session đóng, UP pass native
        let up = try XCTUnwrap(makeMouseUp(.rightMouseUp, at: farPt))
        let consumed = ctrl.handleForTesting(type: .rightMouseUp, event: up)
        XCTAssertFalse(consumed, "UP sau drag phải pass native")
        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải đóng sau UP trong drag")
    }

    // MARK: I7: Drift px in click → only 1 trigger, no double result

    func testI7_smallWobbleDuringHoldDoesNotActivateDrag() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeHoldCtrl(sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // Rung tay 3pt → không vượt ngưỡng → drag bị nuốt
        let wobblePt = CGPoint(x: origin.x + 3, y: origin.y)
        let wobble = try XCTUnwrap(makeMouseDrag(.rightMouseDragged, at: wobblePt))
        ctrl.handleForTesting(type: .rightMouseDragged, event: wobble)
        // Kiểm tra trước UP: didDrag = false và dragForwarded = false
        XCTAssertFalse(
            ctrl.sessionCoordinator.activeSessions[.right]?.didDrag == true,
            "I7: Rung tay 3pt không được kích hoạt drag"
        )
        XCTAssertFalse(
            ctrl.sessionCoordinator.activeSessions[.right]?.dragForwarded == true,
            "I7: dragForwarded phải false với rung tay dưới ngưỡng"
        )

        // UP sau wobble: session ở trạng thái .pending (t1 chưa hết) → handleSessionButtonUp case .pending
        // → trả nil (consumed = true) và đóng session qua runSingleResolution.
        let up = try XCTUnwrap(makeMouseUp(.rightMouseUp, at: wobblePt))
        let upConsumed = ctrl.handleForTesting(type: .rightMouseUp, event: up)
        XCTAssertTrue(upConsumed, "I7: UP sau wobble dưới ngưỡng phải bị consume (session xử lý, không pass native)")
        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "I7: session phải đóng sau UP")
    }
}
