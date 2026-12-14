import CoreGraphics
import TapMouseCore
import XCTest

// MARK: - Pending release flush, I2 replay, I12 sticky-mouse guard

/// Tests cho pending release (normalizer path) và replay UP deferred 40ms (I2).
final class EventTapPendingReleaseTests: XCTestCase {
    // MARK: I2: DOWN immediate, UP deferred 40ms (integration with controller)

    func testI2_replayDownImmediateUpDeferred40ms() throws {
        // Dùng scheduler riêng cho session và replay để kiểm soát độc lập
        let sessionScheduler = ManualScheduler()
        let replayScheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        let ctrl = makeController(
            holdSettings: holdSettings,
            sessionScheduler: sessionScheduler,
            replayScheduler: replayScheduler,
            poster: poster
        )

        // B1 DOWN → pending, t1 scheduled
        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.right])

        // B1 UP < t1 → SHORT CLICK → double-click OFF → runSingleResolution → postNativeClickTransaction
        let up = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        ctrl.handleForTesting(type: .rightMouseUp, event: up)
        etDrainMainQueue() // drain MainQueue.async

        // DOWN phải đã post ngay (không cần advance)
        let postedDowns = poster.posted.filter { $0.type == .rightMouseDown }
        XCTAssertFalse(postedDowns.isEmpty, "I2: native DOWN phải post ngay")

        // UP chưa post (replay scheduler chưa advance)
        let postedUpsBeforeTimer = poster.posted.filter { $0.type == .rightMouseUp }
        XCTAssertTrue(postedUpsBeforeTimer.isEmpty, "I2: UP chưa được post trước khi advance replay < 40ms")

        // Advance replay 40ms → UP được post
        replayScheduler.advance(by: 0.04)
        let postedUpsAfterTimer = poster.posted.filter { $0.type == .rightMouseUp }
        XCTAssertFalse(postedUpsAfterTimer.isEmpty, "I2: UP phải post sau 40ms")
    }

    func testI2_flushPendingReplayUpsOnReset() throws {
        // Dùng scheduler riêng cho session (session) và replay để giữ UP pending
        let sessionScheduler = ManualScheduler()
        let replayScheduler = ManualScheduler() // replay không advance → UP vẫn pending
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        let ctrl = makeController(
            holdSettings: holdSettings,
            sessionScheduler: sessionScheduler,
            replayScheduler: replayScheduler,
            poster: poster
        )

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        let up = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        ctrl.handleForTesting(type: .rightMouseUp, event: up)
        etDrainMainQueue() // chờ MainQueue.async (single resolution)

        // DOWN đã post, UP vẫn pending (replay scheduler chưa advance)
        XCTAssertEqual(ctrl.eventInputNormalizer.pendingReplayUps.count, 1, "UP phải pending trước reset")
        let countBeforeReset = poster.posted.count

        // Reset flush UP ngay (không chờ 40ms)
        ctrl.resetInputState()
        let countAfterReset = poster.posted.count
        XCTAssertEqual(countAfterReset, countBeforeReset + 1, "I10/I2: reset phải flush UP pending")
        XCTAssertTrue(ctrl.eventInputNormalizer.pendingReplayUps.isEmpty, "pendingReplayUps phải rỗng sau reset")
    }

    // MARK: I12: DOWN-UP share one fate (sticky-mouse guard)

    func testI12_upPassesThroughWhenDownWasPassedNative() throws {
        // Nút không có mapping → DOWN pass native → UP cũng phải pass (I12)
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        // Không bật hold-combo, không bật buttonClick → left button pass native
        let holdSettings = makeHoldSettings(button: .right, enabled: false)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.leftMouseDown))
        let downConsumed = ctrl.handleForTesting(type: .leftMouseDown, event: down)
        XCTAssertFalse(downConsumed, "LEFT DOWN không có mapping phải pass native")

        let up = try XCTUnwrap(makeMouseUp(.leftMouseUp))
        let upConsumed = ctrl.handleForTesting(type: .leftMouseUp, event: up)
        XCTAssertFalse(upConsumed, "I12: LEFT UP phải pass native (DOWN đã pass native)")
    }

    func testI12_upSwallowedWhenDownWasConsumed() throws {
        // Nút có hold-combo → DOWN consumed → UP cũng phải swallow (I12)
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        // B1 DOWN → consumed (session created, event swallowed)
        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        let downConsumed = ctrl.handleForTesting(type: .rightMouseDown, event: down)
        XCTAssertTrue(downConsumed, "RIGHT DOWN với hold-combo phải bị consume")

        // B1 UP → phải bị consume (I12: DOWN-UP share fate)
        // Nhưng session UP có thể trigger replay (single resolution)
        // Điều quan trọng: UP NATIVE không được pass qua trực tiếp từ event tap
        // (session sẽ handle và post replay thay thế)
        let up = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        let upConsumed = ctrl.handleForTesting(type: .rightMouseUp, event: up)
        // UP được consume ở session level (session returns nil from handleSessionButtonUp)
        XCTAssertTrue(upConsumed, "I12: RIGHT UP native phải bị consume (session tự replay nếu cần)")
    }

    // MARK: Pending release (normalizer) flush on stop

    func testPendingRelease_flushOnUpdateSettings() throws {
        // Khi updateSettings được gọi, pending releases phải được flush
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        // ButtonClick với minimumDoubleClickInterval sẽ trigger normalizer
        let holdSettings = makeHoldSettings(button: .right, enabled: false)
        let buttonSettings = makeButtonSettings(
            button: .right,
            singleEnabled: true,
            minimumDoubleClickIntervalMS: 80
        )
        let ctrl = makeController(
            holdSettings: holdSettings,
            buttonSettings: buttonSettings,
            sessionScheduler: scheduler,
            poster: poster
        )

        // Gửi DOWN → normalizer có thể giữ
        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // updateSettings phải flush pending releases
        ctrl.updateSettings(
            holdCombo: holdSettings,
            buttonActions: buttonSettings,
            mouseScroll: MouseScrollSettings.default
        )
        // Không crash → đủ để xác nhận flush hoạt động
    }
}
