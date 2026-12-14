import CoreGraphics
import TapMouseCore
import XCTest

// MARK: - GA1: hold UP in .normalClick branch must tell MappingEngine about the release

/// Regression test: sau khi RIGHT DOWN → t1 → HOLD → RIGHT UP (không có longHold),
/// MappingEngine.activePrimaryButton phải là nil để scroll tiếp theo không bị consume.
/// Trước fix: nhánh .normalClick trong handleSessionButtonUp không gọi
/// `mappingEngine.handle(.buttonUp(button), settings:)` → activePrimaryButton còn set.
final class GA1HoldUpMappingEngineReleaseTests: XCTestCase {
    // MARK: - FAIL case: scroll sau hold-UP bị consume (bug trước khi fix)

    /// RIGHT DOWN → advance past t1 → state .hold → RIGHT UP → scroll event.
    /// Scroll phải PASS THROUGH (không bị consumed bởi hold-combo).
    func testGA1_scrollPassesThroughAfterHoldNormalClickUp() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        // Hold-combo layer bật cho .right, có scroll secondary mapping
        let holdSettings = makeHoldSettingsWithScrollCombo(primaryButton: .right, tapActionDelayMS: 250)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        // B1 DOWN
        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải tạo cho RIGHT DOWN")

        // Advance past t1 (250ms) → session chuyển .hold
        etAdvanceDrain(scheduler, by: 0.3)
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .hold, "Session phải ở .hold sau t1")

        // B1 UP trong trạng thái .hold, không có longHold → resolutionAfterHoldUp == .normalClick
        let up = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        ctrl.handleForTesting(type: .rightMouseUp, event: up)
        etDrainMainQueue()

        // Session phải đóng
        XCTAssertNil(ctrl.sessionCoordinator.activeSessions[.right], "Session phải đóng sau RIGHT UP trong .hold")

        // Scroll event ngay sau → PHẢI pass through (không bị consume bởi hold-combo).
        // Bug: activePrimaryButton còn set → engine treat scroll như hold-combo secondary.
        let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: 1))
        let consumed = ctrl.handleForTesting(type: .scrollWheel, event: scroll)
        XCTAssertFalse(
            consumed,
            "GA1: scroll sau hold-UP (.normalClick) phải pass through — engine phải đã clear activePrimaryButton"
        )
    }

    /// Kiểm tra thêm: 2 scroll event liên tiếp sau hold-UP đều pass through (không có state stale).
    func testGA1_multipleScrollsPassThroughAfterHoldNormalClickUp() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettingsWithScrollCombo(primaryButton: .right, tapActionDelayMS: 250)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        etAdvanceDrain(scheduler, by: 0.3)
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .hold)

        let up = try XCTUnwrap(makeMouseUp(.rightMouseUp))
        ctrl.handleForTesting(type: .rightMouseUp, event: up)
        etDrainMainQueue()

        for delta in 1 ... 3 {
            let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: Int32(delta)))
            let consumed = ctrl.handleForTesting(type: .scrollWheel, event: scroll)
            XCTAssertFalse(consumed, "GA1: scroll \(delta) sau hold-UP phải pass through")
        }
    }

    /// Control case: scroll TRONG hold phải bị consumed (đảm bảo test không là false-positive).
    func testGA1_scrollDuringHoldIsConsumed() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let holdSettings = makeHoldSettingsWithScrollCombo(primaryButton: .right, tapActionDelayMS: 250)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        let down = try XCTUnwrap(makeMouseDown(.rightMouseDown))
        ctrl.handleForTesting(type: .rightMouseDown, event: down)
        etAdvanceDrain(scheduler, by: 0.3)
        XCTAssertEqual(ctrl.sessionCoordinator.activeSessions[.right]?.state, .hold)

        // Scroll TRONG hold → phải bị consume (control assertion)
        let scroll = try XCTUnwrap(makeDiscreteScroll(deltaY: 1))
        let consumed = ctrl.handleForTesting(type: .scrollWheel, event: scroll)
        XCTAssertTrue(consumed, "Control: scroll trong hold phải bị consume")
    }
}
