import CoreGraphics
import TapMouseCore
import XCTest

// MARK: - Double-click path tests (clickPending → secondClick → double resolution)

/// Tests for the double-click state machine path in EventTapController+SessionHandling.swift.
/// Covers: clickPending, handleT2Expired (single resolution via t2), secondClick → double action.
final class EventTapDoubleClickTests: XCTestCase {
    // MARK: t2 expired → single resolution (no second DOWN)

    func testT2Expired_singleActionFires() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let runner = ETStubActionRunner()
        let singleAction = UserAction.catalogAction(actionId: "single_dbl_test")
        let doubleAction = UserAction.catalogAction(actionId: "double_dbl_test")
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 150)
        let buttonSettings = makeButtonSettings(
            button: .right,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: true,
            doubleAction: doubleAction,
            doubleClickWindowMS: 300
        )
        let ctrl = makeController(
            holdSettings: holdSettings,
            buttonSettings: buttonSettings,
            sessionScheduler: scheduler,
            poster: poster,
            runner: runner
        )

        // B1 DOWN → pending, t1 scheduled
        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.right])

        // B1 UP < t1 → SHORT CLICK → double is armed → clickPending
        let up = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        ctrl.handleForTesting(type: .rightMouseUp, event: up)
        // Session should be in clickPending state now
        XCTAssertEqual(
            ctrl.sessionCoordinator.activeSessions[.right]?.state,
            .clickPending,
            "Session phải ở clickPending sau short click với double armed"
        )

        // t2 expires (no second DOWN) → single resolution
        etAdvanceDrain(scheduler, by: 0.5)

        // Single action must have run
        let singleRan = runner.ran.contains(where: {
            if case let .catalogAction(id) = $0 {
                return id == "single_dbl_test"
            }
            return false
        })
        XCTAssertTrue(singleRan, "t2 expired: single action phải chạy khi không có click thứ hai")
        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải đóng sau t2 expired")
    }

    // MARK: Second DOWN → secondClick state

    func testSecondDown_transitionsToSecondClickState() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let runner = ETStubActionRunner()
        let doubleAction = UserAction.catalogAction(actionId: "double_dbl_test")
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 150)
        let buttonSettings = makeButtonSettings(
            button: .right,
            doubleEnabled: true,
            doubleAction: doubleAction,
            doubleClickWindowMS: 400
        )
        let ctrl = makeController(
            holdSettings: holdSettings,
            buttonSettings: buttonSettings,
            sessionScheduler: scheduler,
            poster: poster,
            runner: runner
        )

        // B1 DOWN → pending
        let down1 = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down1)

        // B1 UP < t1 → clickPending
        let up1 = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        ctrl.handleForTesting(type: .rightMouseUp, event: up1)
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .clickPending)

        // B1 DOWN second time < t2 → secondClick
        let down2 = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down2)
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .secondClick, "Second DOWN phải chuyển sang secondClick")
    }

    // MARK: Second DOWN + UP → double action fires

    func testDoubleClick_firesDoubleAction() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let runner = ETStubActionRunner()
        let doubleAction = UserAction.catalogAction(actionId: "double_dbl_action")
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 150)
        let buttonSettings = makeButtonSettings(
            button: .right,
            doubleEnabled: true,
            doubleAction: doubleAction,
            doubleClickWindowMS: 400
        )
        let ctrl = makeController(
            holdSettings: holdSettings,
            buttonSettings: buttonSettings,
            sessionScheduler: scheduler,
            poster: poster,
            runner: runner
        )

        // B1 DOWN
        let down1 = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down1)

        // B1 UP → clickPending
        let up1 = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        ctrl.handleForTesting(type: .rightMouseUp, event: up1)
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .clickPending)

        // B1 DOWN second time → secondClick
        let down2 = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down2)
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .secondClick)

        // B1 UP → DOUBLE → double action fires
        let up2 = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        ctrl.handleForTesting(type: .rightMouseUp, event: up2)
        etDrainMainQueue()

        let doubleRan = runner.ran.contains(where: {
            if case let .catalogAction(id) = $0 {
                return id == "double_dbl_action"
            }
            return false
        })
        XCTAssertTrue(doubleRan, "Double click phải kích hoạt double action")
        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải đóng sau double click")
    }

    // MARK: Double armed but no double action → fallback to single replay

    func testDoubleArmedNoAction_fallbackSingleReplay() throws {
        let sessionScheduler = ManualScheduler()
        let replayScheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        // Double enabled but no doubleAction set (uses .noAction default)
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 150)
        let buttonSettings = makeButtonSettings(
            button: .right,
            doubleEnabled: true,
            doubleAction: .noAction, // No real action — test fallback
            doubleClickWindowMS: 400
        )
        let ctrl = makeController(
            holdSettings: holdSettings,
            buttonSettings: buttonSettings,
            sessionScheduler: sessionScheduler,
            replayScheduler: replayScheduler,
            poster: poster
        )

        let down1 = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down1)

        let up1 = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        ctrl.handleForTesting(type: .rightMouseUp, event: up1)

        let down2 = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down2)

        // UP in secondClick with doubleAction == nil (no mapping for double) → fallback
        let up2 = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        ctrl.handleForTesting(type: .rightMouseUp, event: up2)
        etDrainMainQueue()

        // Native DOWN must be posted (fallback replay)
        let postedDowns = poster.posted.filter { $0.type == .rightMouseDown }
        XCTAssertFalse(postedDowns.isEmpty, "Fallback: native DOWN phải post khi doubleAction bị nil")
    }

    // MARK: clickPending state: UP in clickPending does nothing

    func testClickPendingState_upReturnedNil() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let doubleAction = UserAction.catalogAction(actionId: "double_pending")
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 150)
        let buttonSettings = makeButtonSettings(
            button: .right,
            doubleEnabled: true,
            doubleAction: doubleAction,
            doubleClickWindowMS: 400
        )
        let ctrl = makeController(
            holdSettings: holdSettings,
            buttonSettings: buttonSettings,
            sessionScheduler: scheduler,
            poster: poster
        )

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        let up = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        ctrl.handleForTesting(type: .rightMouseUp, event: up)
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .clickPending)

        // Session still open in clickPending — wait for t2
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải còn trong clickPending")
    }

    // MARK: closeSession on a session that has dragForwarded = true

    func testCloseSession_withDragForwarded_postsNativeUp() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 150)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        let origin = CGPoint(x: 100, y: 100)
        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // Drag past threshold → dragForwarded = true
        let farPt = CGPoint(x: origin.x + 20, y: origin.y)
        let drag = try XCTUnwrap(makeMouseDrag(.rightMouseDragged, at: farPt))
        ctrl.handleForTesting(type: .rightMouseDragged, event: drag)
        XCTAssertTrue(ctrl.sessionCoordinator.activeSessions[.right]?.dragForwarded == true)

        poster.reset()
        // closeSession on a drag-forwarded session should post a native UP
        ctrl.sessionCoordinator.closeSession(.right)
        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "closeSession phải đóng session")
        // postNativeUp đi qua eventPoster: test bắt được UP thay vì phát sự kiện chuột thật vào hệ thống.
        XCTAssertEqual(poster.posted.count, 1, "closeSession của phiên đã forward drag phải post đúng một native UP")
        XCTAssertEqual(poster.posted.first?.type, .rightMouseUp)
    }
}
