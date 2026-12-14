import CoreGraphics
import TapMouseCore
import XCTest

// MARK: - I1: Hold-combo consumes scroll; I5: hold released

/// Tests cho hold-combo path: B1 DOWN → t1 expires → HOLD → scroll event consumed (I1).
final class EventTapHoldComboTests: XCTestCase {
    // MARK: I1: scroll consumed when primary is in HOLD

    func testI1_armedHoldComboConsumesScroll() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettingsWithScrollCombo(primaryButton: .right, tapActionDelayMS: 250)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        // B1 DOWN → pending, t1 scheduled
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải tạo cho B1 DOWN")

        // t1 expires → HOLD
        scheduler.advance(by: 0.3)
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .hold, "Session phải ở HOLD sau t1")

        // Scroll event khi đang HOLD → phải bị tiêu hoá (trả nil = consumed)
        let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: 3))
        let consumed = ctrl.handleForTesting(type: .scrollWheel, event: scroll)
        XCTAssertTrue(consumed, "I1: scroll phải bị consume khi hold-combo đang arm")
    }

    func testI1_scrollPassesThroughWhenNoPrimaryHeld() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettingsWithScrollCombo(primaryButton: .right, tapActionDelayMS: 250)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: 3))
        let consumed = ctrl.handleForTesting(type: .scrollWheel, event: scroll)
        // Không có primary held → scroll không bị consume bởi combo
        XCTAssertFalse(consumed, "Scroll phải pass through khi không có primary hold-combo đang hoạt động")
    }

    func testI1_scrollConsumedBeforeT1WithComboB2() throws {
        // B2 đến trước t1 → COMBO → scroll sau đó cũng bị consume (I1)
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettingsWithScrollCombo(primaryButton: .right, tapActionDelayMS: 250)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // Scroll trước t1 → combo chiếm → session consumedByCombo
        let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: 3))
        let consumed = ctrl.handleForTesting(type: .scrollWheel, event: scroll)
        XCTAssertTrue(consumed, "I1: scroll trước t1 phải bị consume khi hold-combo layer bật")
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .consumedByCombo, "Session phải chuyển consumedByCombo")
    }

    // MARK: I5: Long Hold fired → UP closes without replay

    func testI5_longHoldFiredUpClosesNoReplay() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let runner = ETStubActionRunner()
        let longHoldAction = UserAction.catalogAction(actionId: "lh_test")
        let buttonSettings = makeButtonSettings(
            button: .right,
            longHoldEnabled: true,
            longHoldAction: longHoldAction,
            longHoldDelayMS: 500
        )
        let holdSettings = makeHoldSettings(button: .right, enabled: false)
        let ctrl = makeController(
            holdSettings: holdSettings,
            buttonSettings: buttonSettings,
            sessionScheduler: scheduler,
            poster: poster,
            runner: runner
        )

        // B1 DOWN
        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        // t1 expires → HOLD (hold path từ buttonClickRecognizer, nhưng hold settings không bật)
        // Với hold-combo OFF nhưng longHold ON, button đi qua buttonClickRecognizer path
        // không tạo session → test không applicable trong hold-combo path
        // Test I5 đúng nghĩa: cần hold-combo layer ON + longHold ON cùng lúc

        // Reset và dùng hold-combo path với longHold
        ctrl.resetInputState()
        poster.reset()
        runner.ran.removeAll()

        let holdSettingsWithLH = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        let buttonSettingsWithLH = makeButtonSettings(
            button: .right,
            longHoldEnabled: true,
            longHoldAction: longHoldAction,
            longHoldDelayMS: 500
        )
        let ctrl2 = makeController(
            holdSettings: holdSettingsWithLH,
            buttonSettings: buttonSettingsWithLH,
            sessionScheduler: scheduler,
            poster: poster,
            runner: runner
        )

        let down2 = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl2.handleForTesting(type: .rightMouseDown, event: down2)
        XCTAssertNotNil(ctrl2.sessionCoordinator.activeSessions[.right])

        // Advance past longHoldDelay → longHold fires
        etAdvanceDrain(scheduler, by: 0.6)
        XCTAssertTrue(ctrl2.sessionCoordinator.activeSessions[.right]?.longHoldFired == true, "longHoldFired phải là true")
        XCTAssertFalse(runner.ran.isEmpty, "Long hold action phải chạy")

        // B1 UP → I5: đóng session, không replay
        let up = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        ctrl2.handleForTesting(type: .rightMouseUp, event: up)

        etAdvanceDrain(scheduler, by: 0.1)
        // Session đóng
        XCTAssertNil(ctrl2.sessionCoordinator.activeSessions[.right], "Session phải đóng sau B1 UP (I5)")
        // Không replay native click (không có DOWN/UP native được post bởi poster)
        let nativeUps = poster.posted.filter { $0.type == .rightMouseUp }
        XCTAssertTrue(nativeUps.isEmpty, "I5: không được replay click khi longHold đã fired")
    }

    func testI5_holdWithoutLongHoldFiresNormalClick() throws {
        // HOLD mà longHold chưa chạy → B1 UP nên resolve như 1 click
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let runner = ETStubActionRunner()
        let singleAction = UserAction.catalogAction(actionId: "single_test")
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        let buttonSettings = makeButtonSettings(
            button: .right,
            singleEnabled: true,
            singleAction: singleAction
        )
        let ctrl = makeController(
            holdSettings: holdSettings,
            buttonSettings: buttonSettings,
            sessionScheduler: scheduler,
            poster: poster,
            runner: runner
        )

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // t1 expires → HOLD (nhưng không có longHold)
        etAdvanceDrain(scheduler, by: 0.3)
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .hold)
        XCTAssertFalse(ctrl.sessionCoordinator.activeSessions[.right]?.longHoldFired == true)

        let up = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        ctrl.handleForTesting(type: .rightMouseUp, event: up)
        etAdvanceDrain(scheduler, by: 0.05)

        // Single action phải chạy (normal click resolution)
        XCTAssertFalse(runner.ran.isEmpty, "I5: B1 UP trong HOLD mà longHold chưa fired → chạy single action")
    }
}
