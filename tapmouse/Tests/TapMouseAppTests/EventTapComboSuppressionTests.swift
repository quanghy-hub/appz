import CoreGraphics
import TapMouseCore
import XCTest

// MARK: - Combo suppression: PressGestureExclusion.blocks path, OtherMouse, secondary buttons

/// Tests for processComboDecision suppression and secondary/OtherMouse routing paths.
final class EventTapComboSuppressionTests: XCTestCase {
    // MARK: Combo suppressed after drag forwarded (PressGestureExclusion.blocks)

    func testComboSuppressed_afterDragForwarded() throws {
        // When drag is active (dragForwarded=true) and a scroll comes in,
        // the combo should not consume it — PressGestureExclusion.blocks returns true.
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettingsWithScrollCombo(primaryButton: .right, tapActionDelayMS: 250)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        let origin = CGPoint(x: 200, y: 200)

        // B1 DOWN → pending
        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.right])

        // Drag past threshold → dragForwarded = true
        let farPt = CGPoint(x: origin.x + 20, y: origin.y)
        let drag = try XCTUnwrap(makeMouseDrag(.rightMouseDragged, at: farPt))
        ctrl.handleForTesting(type: .rightMouseDragged, event: drag)
        XCTAssertTrue(ctrl.sessionCoordinator.activeSessions[.right]?.dragForwarded == true)

        // Scroll during drag → PressGestureExclusion should suppress combo → scroll passes through
        let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: 2))
        let consumed = ctrl.handleForTesting(type: .scrollWheel, event: scroll)
        // Combo suppressed → event NOT consumed
        XCTAssertFalse(consumed, "Scroll sau drag phải pass (combo suppressed by drag exclusion)")
    }

    // MARK: OtherMouse button routing (button3 with hold-combo enabled)

    func testOtherMouseDown_button3_holdComboEnabled_consumed() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        // Default hold settings has button3/button4 enabled
        let ctrl = makeController(sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.otherMouseDown, buttonNum: 3))
        let consumed = ctrl.handleForTesting(type: .otherMouseDown, event: down)
        // button3 has hold-combo enabled → DOWN consumed (session created)
        XCTAssertTrue(consumed, "otherMouseDown button3 với hold-combo bật phải bị consume")
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.button3], "Session phải tạo cho button3")
    }

    func testOtherMouseUp_button3_holdComboEnabled_sessionClosed() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeController(sessionScheduler: scheduler, poster: poster)

        // DOWN first → creates session
        let down = try XCTUnwrap(makeMouseDown(.otherMouseDown, buttonNum: 3))
        ctrl.handleForTesting(type: .otherMouseDown, event: down)
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.button3])

        // UP → session closes (hold-combo path: short click replays or closes)
        let up = try XCTUnwrap(makeMouseUp(.otherMouseUp, buttonNum: 3))
        ctrl.handleForTesting(type: .otherMouseUp, event: up)
        // Session transitions after UP (may still be in clickPending or closed by single resolution)
        // Key invariant: not still in .pending
        XCTAssertNotEqual(ctrl.sessionCoordinator.activeSessions[.button3]?.state, .pending, "Session phải rời khỏi pending sau UP")
    }

    func testOtherMouseDragged_button3_holdCombo_swallowedBelowThreshold() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeController(sessionScheduler: scheduler, poster: poster)

        let origin = CGPoint(x: 100, y: 100)
        let down = try XCTUnwrap(makeMouseDown(.otherMouseDown, buttonNum: 3))
        ctrl.handleForTesting(type: .otherMouseDown, event: down)
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.button3])

        // Drag below threshold (5pt) → swallowed by hold-combo session (I3)
        let nearPt = CGPoint(x: origin.x + 5, y: origin.y)
        let drag = try XCTUnwrap(makeMouseDrag(.otherMouseDragged, at: nearPt, buttonNum: 3))
        let consumed = ctrl.handleForTesting(type: .otherMouseDragged, event: drag)
        XCTAssertTrue(consumed, "otherMouseDragged button3 < threshold phải bị nuốt (I3)")
    }

    // MARK: Secondary button consumed by combo after hold-combo activated

    func testSecondaryButton_consumedByComboAfterHoldActive() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettingsWithScrollCombo(primaryButton: .right, tapActionDelayMS: 150)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        // B1 DOWN → pending
        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // t1 expires → HOLD
        scheduler.advance(by: 0.2)
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .hold)

        // Scroll event when HOLD → consumed (I1)
        let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: 1))
        let consumed = ctrl.handleForTesting(type: .scrollWheel, event: scroll)
        XCTAssertTrue(consumed, "I1: scroll phải bị consume khi hold đang active")
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .consumedByCombo)
    }

    // MARK: LongHold suppressed when drag already claimed

    func testLongHoldFired_suppressedAfterDrag() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let runner = ETStubActionRunner()
        let longHoldAction = UserAction.catalogAction(actionId: "lh_drag_suppressed")
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 150)
        let buttonSettings = makeButtonSettings(
            button: .right,
            longHoldEnabled: true,
            longHoldAction: longHoldAction,
            longHoldDelayMS: 300
        )
        let ctrl = makeController(
            holdSettings: holdSettings,
            buttonSettings: buttonSettings,
            sessionScheduler: scheduler,
            poster: poster,
            runner: runner
        )

        let origin = CGPoint(x: 200, y: 200)
        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // Drag past threshold → dragForwarded = true (gesture claimed by drag)
        let farPt = CGPoint(x: origin.x + 20, y: origin.y)
        let drag = try XCTUnwrap(makeMouseDrag(.rightMouseDragged, at: farPt))
        ctrl.handleForTesting(type: .rightMouseDragged, event: drag)
        XCTAssertTrue(ctrl.sessionCoordinator.activeSessions[.right]?.dragForwarded == true)

        // Advance past longHoldDelay → longHold should be suppressed (drag already claimed)
        etAdvanceDrain(scheduler, by: 0.5)

        // longHoldFired must NOT be true (drag exclusion blocked it)
        XCTAssertFalse(ctrl.sessionCoordinator.activeSessions[.right]?.longHoldFired == true, "longHold phải bị suppress khi drag đã chiếm cú bấm")
        // Action must NOT have run
        let lhRan = runner.ran.contains(where: {
            if case let .catalogAction(id) = $0 {
                return id == "lh_drag_suppressed"
            }
            return false
        })
        XCTAssertFalse(lhRan, "longHold action không được chạy khi drag đã chiếm")
    }

    // MARK: Hold combo with UP in consumedByCombo state → closed, no replay

    func testUpInConsumedByCombo_closesSessionNoReplay() throws {
        let sessionScheduler = ManualScheduler()
        let replayScheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettingsWithScrollCombo(primaryButton: .right, tapActionDelayMS: 150)
        let ctrl = makeController(
            holdSettings: holdSettings,
            sessionScheduler: sessionScheduler,
            replayScheduler: replayScheduler,
            poster: poster
        )

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // Scroll → consumedByCombo
        let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: 2))
        ctrl.handleForTesting(type: .scrollWheel, event: scroll)
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .consumedByCombo)

        poster.reset()
        replayScheduler.advance(by: 0) // no pending UPs

        // B1 UP → session closes, no native replay
        let up = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        ctrl.handleForTesting(type: .rightMouseUp, event: up)
        replayScheduler.advance(by: 0.1)

        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải đóng sau UP trong consumedByCombo")
        // No replay events posted
        XCTAssertTrue(poster.posted.isEmpty, "consumedByCombo UP: không được replay native click")
    }

    // MARK: updateSettings flushes pending releases

    func testUpdateSettings_flushesAndUpdatesSettings() {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettings(button: .right, enabled: true)
        let newScrollSettings = MouseScrollSettings.default
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        // updateSettings must not crash
        ctrl.updateSettings(holdCombo: holdSettings, buttonActions: ButtonActionSettings.default, mouseScroll: newScrollSettings)
        XCTAssertTrue(ctrl.eventInputNormalizer.pendingReleaseEvents.isEmpty, "updateSettings phải flush pending releases")
    }
}
