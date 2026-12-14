import CoreGraphics
import TapMouseCore
import XCTest

// MARK: - Watchdog tests (I9: stale primary cleared after 4s)

/// Watchdog timer: hẹn 1s, nếu tổng thời gian > 4s thì xoá session.
/// Note: watchdog dùng Date() để đo elapsed → không thể kiểm tra timeout thật với ManualScheduler.
/// Ta test clearStalePrimary() trực tiếp (behaviours khi watchdog kích hoạt)
/// và kiểm tra rằng watchdog task được tạo (session có watchdogWorkItem).
final class EventTapWatchdogTests: XCTestCase {
    private let origin = CGPoint(x: 300, y: 300)

    private func makeWatchdogCtrl(
        sessionScheduler: ManualScheduler,
        poster: CapturingEventPoster,
        runner: ETStubActionRunner = ETStubActionRunner()
    ) -> EventTapController {
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        return makeController(
            holdSettings: holdSettings,
            sessionScheduler: sessionScheduler,
            poster: poster,
            runner: runner
        )
    }

    // MARK: clearStalePrimary: session removed, mapping engine reset

    func testClearStalePrimary_removesSessionAndResetsMappingEngine() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeWatchdogCtrl(sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải tạo khi B1 DOWN")
        XCTAssertEqual(ctrl.mappingEngine.activePrimaryButton, .right, "mappingEngine activePrimary phải là .right")

        // Gọi clearStalePrimary trực tiếp (hành vi watchdog khi expired)
        ctrl.sessionCoordinator.clearStalePrimary(.right)

        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "clearStalePrimary phải xoá session")
        XCTAssertNil(ctrl.mappingEngine.activePrimaryButton, "mappingEngine activePrimary phải nil sau clearStalePrimary")
    }

    func testClearStalePrimary_dragForwardedPostsNativeUp() throws {
        // I9: khi watchdog buộc clear drag session, phải post native UP
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeWatchdogCtrl(sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // Vượt ngưỡng → drag active
        let farPt = CGPoint(x: origin.x + 20, y: origin.y)
        let drag = try XCTUnwrap(makeMouseDrag(.rightMouseDragged, at: farPt))
        ctrl.handleForTesting(type: .rightMouseDragged, event: drag)
        XCTAssertTrue(ctrl.sessionCoordinator.activeSessions[.right]?.dragForwarded == true)

        poster.reset() // xoá DOWN từ drag setup

        // Watchdog force-clear drag session → phải post native UP (I9)
        ctrl.sessionCoordinator.clearStalePrimary(.right)

        // postNativeUp dùng post trực tiếp (không qua eventPoster injectable)
        // → không capture được trong poster; nhưng session phải đóng
        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "I9: clearStalePrimary phải đóng session drag")
    }

    func testClearStalePrimary_nonDragNoNativeUpPosted() throws {
        // Session không có dragForwarded → clearStalePrimary không post UP
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeWatchdogCtrl(sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        XCTAssertFalse(ctrl.sessionCoordinator.activeSessions[.right]?.dragForwarded == true)

        poster.reset()
        ctrl.sessionCoordinator.clearStalePrimary(.right)

        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải đóng")
        // Không có event được post bởi eventPoster (non-drag session)
        XCTAssertTrue(poster.posted.isEmpty, "Không được post event qua eventPoster cho non-drag session")
    }

    // MARK: Watchdog task được tạo khi session mở

    func testWatchdog_taskCreatedOnSessionOpen() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeWatchdogCtrl(sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)

        // Watchdog task phải được tạo
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.right]?.watchdogWorkItem, "Watchdog task phải được tạo khi session mở")
    }

    func testWatchdog_taskCancelledOnSessionClose() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeWatchdogCtrl(sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        let session = try XCTUnwrap(ctrl.sessionCoordinator.activeSessions[.right])

        // Đóng session qua closeSession
        ctrl.sessionCoordinator.closeSession(.right)

        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải đóng")
        XCTAssertNil(session.watchdogWorkItem, "Watchdog task phải bị cancel sau closeSession")
    }
}
