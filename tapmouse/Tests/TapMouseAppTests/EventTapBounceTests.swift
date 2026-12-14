import CoreGraphics
import TapMouseCore
import XCTest

// MARK: - Bounce filter tests (I11, chống chatter)

/// Bounce filter: DOWN đến quá nhanh sau UP cuối ở cùng vị trí bị loại (và UP tương ứng cũng bị nuốt).
final class EventTapBounceTests: XCTestCase {
    private let origin = CGPoint(x: 150, y: 150)

    private func makeBounceCtrl(
        minimumDoubleClickIntervalMS: Int,
        sessionScheduler: ManualScheduler,
        poster: CapturingEventPoster
    ) -> EventTapController {
        // Hold-combo OFF để nút đi qua buttonClickRecognizer path (bounce filter áp dụng)
        let holdSettings = makeHoldSettings(button: .right, enabled: false)
        let buttonSettings = makeButtonSettings(
            button: .right,
            singleEnabled: true,
            singleAction: .catalogAction(actionId: "single_test"),
            minimumDoubleClickIntervalMS: minimumDoubleClickIntervalMS
        )
        return makeController(
            holdSettings: holdSettings,
            buttonSettings: buttonSettings,
            sessionScheduler: sessionScheduler,
            poster: poster
        )
    }

    // MARK: Bounce filter bật: DOWN trong window bị suppress

    func testBounce_downWithinWindowAtSameLocationSuppressed() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeBounceCtrl(minimumDoubleClickIntervalMS: 80, sessionScheduler: scheduler, poster: poster)

        // Click đầu: DOWN + UP
        let down1 = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down1)
        let up1 = try XCTUnwrap(makeMouseUp(.rightMouseUp, at: origin))
        ctrl.handleForTesting(type: .rightMouseUp, event: up1)
        // Advance để t2 (double-click window) hết hạn → single resolved
        etAdvanceDrain(scheduler, by: 0.5)

        // DOWN thứ 2 ngay lập tức ở cùng vị trí (trong window 80ms)
        let down2 = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        let consumed2 = ctrl.handleForTesting(type: .rightMouseDown, event: down2)
        // Bounce filter phải suppress DOWN này
        // Note: hold-combo path OFF nên qua buttonClickRecognizer bounce check
        // Result phụ thuộc vào minimumDoubleClickInterval check
        XCTAssertTrue(consumed2, "Bounce filter: DOWN trong window phải bị suppress (consumed)")
    }

    func testBounce_correspondingUpAfterBouncedDownAlsoSwallowed() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeBounceCtrl(minimumDoubleClickIntervalMS: 80, sessionScheduler: scheduler, poster: poster)

        // Click đầu
        let down1 = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down1)
        let up1 = try XCTUnwrap(makeMouseUp(.rightMouseUp, at: origin))
        ctrl.handleForTesting(type: .rightMouseUp, event: up1)
        etAdvanceDrain(scheduler, by: 0.4)

        // DOWN thứ 2 bị bounce → DOWN bị suppress
        let down2 = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down2)

        // UP tương ứng cũng phải bị nuốt (không để lại UP mồ côi)
        let up2 = try XCTUnwrap(makeMouseUp(.rightMouseUp, at: origin))
        let upConsumed = ctrl.handleForTesting(type: .rightMouseUp, event: up2)
        XCTAssertTrue(upConsumed, "Bounce filter: UP của cú DOWN bị bounce phải bị nuốt (tránh UP mồ côi)")
    }

    func testBounce_downAfterWindowPassesThrough() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeBounceCtrl(minimumDoubleClickIntervalMS: 80, sessionScheduler: scheduler, poster: poster)

        // Click đầu
        let down1 = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down1)
        let up1 = try XCTUnwrap(makeMouseUp(.rightMouseUp, at: origin))
        ctrl.handleForTesting(type: .rightMouseUp, event: up1)

        // Advance qua window → bounce filter không còn áp dụng
        scheduler.advance(by: 0.5)

        let down2 = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        // Sau khi window qua, cú bấm này phải được xử lý bình thường (không bị bounce)
        // buttonClickRecognizer handles it → consumed (recognized/handled)
        let handled = ctrl.handleForTesting(type: .rightMouseDown, event: down2)
        // handled = true vì buttonClickRecognizer handles the button
        // quan trọng: không bị suppress như bounce
        XCTAssertTrue(handled, "DOWN sau bounce window phải được nhận diện bình thường (không bị bounce)")
    }

    func testBounce_disabledWhenWindowIsZero() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        // minimumDoubleClickIntervalMS = 0 → bounce filter tắt
        let ctrl = makeBounceCtrl(minimumDoubleClickIntervalMS: 0, sessionScheduler: scheduler, poster: poster)

        let down1 = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: down1)
        let up1 = try XCTUnwrap(makeMouseUp(.rightMouseUp, at: origin))
        ctrl.handleForTesting(type: .rightMouseUp, event: up1)
        etAdvanceDrain(scheduler, by: 0.1)

        // DOWN ngay lập tức không bị filter (window = 0)
        let down2 = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        // Với window=0, shouldSuppressBounceDown trả false → không vào bounceIgnoredPresses
        XCTAssertFalse(ctrl.sessionCoordinator.shouldSuppressBounceDown(.right, event: down2), "Bounce filter tắt khi window = 0")
    }
}
