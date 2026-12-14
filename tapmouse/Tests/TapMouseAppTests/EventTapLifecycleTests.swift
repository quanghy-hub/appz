import CoreGraphics
import TapMouseCore
import XCTest

// MARK: - Lifecycle tests: tapDisabledByTimeout, trust cache, generated tag

final class EventTapLifecycleTests: XCTestCase {
    // MARK: tapDisabledByTimeout → reset + re-enable path

    func testTapDisabledByTimeout_resetsInputStateAndPassesThrough() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        // Mở session
        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải mở trước khi tap bị disable")

        // tapDisabledByTimeout: tap gửi event loại .tapDisabledByTimeout
        // Fake event (loại bất kỳ, chỉ cần type == .tapDisabledByTimeout)
        let fakeEvent = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        let consumed = ctrl.handleForTesting(type: .tapDisabledByTimeout, event: fakeEvent)

        // Phải pass through (trả về event gốc, không consume)
        XCTAssertFalse(consumed, "tapDisabledByTimeout phải pass through event")
        // Input state phải được reset (session xoá)
        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải xoá sau tapDisabledByTimeout reset")
    }

    func testTapDisabledByUserInput_resetsInputStateAndPassesThrough() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.right])

        let fakeEvent = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        let consumed = ctrl.handleForTesting(type: .tapDisabledByUserInput, event: fakeEvent)

        XCTAssertFalse(consumed, "tapDisabledByUserInput phải pass through event")
        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải xoá sau tapDisabledByUserInput")
    }

    // MARK: Accessibility not trusted → pass through (không consume)

    func testAccessibilityNotTrusted_allEventsPassThrough() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        let ctrl = makeController(
            holdSettings: holdSettings,
            sessionScheduler: scheduler,
            trustProvider: { false }, // Accessibility không được cấp
            poster: poster
        )

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        let consumed = ctrl.handleForTesting(type: .rightMouseDown, event: down)

        XCTAssertFalse(consumed, "Khi Accessibility không được cấp, mọi event phải pass through")
        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "Không tạo session khi trust = false")
    }

    func testAccessibilityNotTrusted_existingSessionsReset() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)

        var trusted = true
        let ctrl = makeController(
            holdSettings: holdSettings,
            sessionScheduler: scheduler,
            trustProvider: { trusted },
            poster: poster
        )

        // Tạo session khi trusted = true
        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.right])

        // Trust thay đổi → false
        trusted = false
        ctrl.trustCache.refresh()

        // Event kế tiếp → reset + pass through
        let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: 1))
        let consumed = ctrl.handleForTesting(type: .scrollWheel, event: scroll)
        XCTAssertFalse(consumed, "Event phải pass through khi trust mất")
        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải xoá khi trust mất")
    }

    // MARK: TapMouse-generated events pass through without processing

    func testTapMouseGeneratedTag_passesThrough() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        down.setIntegerValueField(.eventSourceUserData, value: TapMouseConstants.eventSourceTag)

        let consumed = ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // Event tự post không được consume (bypass FSM hoàn toàn)
        XCTAssertFalse(consumed, "TapMouse-generated event phải pass through (không vào FSM)")
        // Không tạo session (vì event bypass hoàn toàn)
        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "Không tạo session cho TapMouse-generated event")
    }

    func testTapMouseGeneratedTag_pressLedgerRecordsSynthetic() throws {
        // Event tự post phải ghi vào pressLedger (I12)
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        down.setIntegerValueField(.eventSourceUserData, value: TapMouseConstants.eventSourceTag)

        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // pressLedger phải đã ghi synthetic DOWN (để UP thật sau đó khớp đúng)
        // Không có public API để kiểm tra pressLedger state trực tiếp,
        // nhưng có thể verify bằng cách gửi UP thật và xem nó pass
        let up = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        let upConsumed = ctrl.handleForTesting(type: .rightMouseUp, event: up)
        // UP thật sau synthetic DOWN phải pass (ledger forcePass)
        XCTAssertFalse(upConsumed, "UP thật sau synthetic DOWN phải pass through (I12 forcePass)")
    }

    // MARK: resetInputState flushes pending replay UPs (I10)

    func testResetInputState_flushesPendingReplayUps() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettings(button: .right, enabled: false)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        // Tạo pending replay UP trực tiếp
        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        let up = try XCTUnwrap(makeMouseUp(.rightMouseUp))

        ctrl.eventInputNormalizer.postNativeClickTransaction(down: down, up: up)
        XCTAssertEqual(poster.posted.count, 1, "DOWN phải post ngay")
        XCTAssertEqual(ctrl.eventInputNormalizer.pendingReplayUps.count, 1, "UP phải pending")

        // Reset → flush UP
        ctrl.resetInputState()
        XCTAssertEqual(poster.posted.count, 2, "I10: resetInputState phải flush UP pending")
        XCTAssertTrue(ctrl.eventInputNormalizer.pendingReplayUps.isEmpty, "pendingReplayUps phải rỗng sau reset")
    }
}
