import CoreGraphics
import TapMouseCore
import XCTest

// MARK: - Helpers

/// Poster có thể kiểm soát: ghi lại event, không thực sự post lên hệ thống.
private final class CapturingPoster {
    var posted: [CGEvent] = []
    lazy var post: (CGEvent) -> Void = { [weak self] event in
        self?.posted.append(event)
    }
}

private func makeMouseEvent(_ type: CGEventType) throws -> CGEvent {
    let event = try XCTUnwrap(
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: .zero, mouseButton: .center)
    )
    event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(MouseButton.button3.rawValue))
    return event
}

private func makeEventTapController(scheduler: ManualScheduler) -> EventTapController {
    let holdSettings = HoldComboSettings.default
    let buttonSettings = ButtonActionSettings.default
    let scrollSettings = MouseScrollSettings.default
    let engine = MappingEngine()
    let runner = ActionRunner()
    let controller = EventTapController(
        holdComboSettings: holdSettings,
        buttonActionSettings: buttonSettings,
        mouseScrollSettings: scrollSettings,
        mappingEngine: engine,
        actionRunner: runner
    )
    controller.replayScheduler = scheduler
    return controller
}

// MARK: - Item 2 (Invariant I2): DOWN is immediate, UP is deferred

/// I2: postNativeClickTransaction phải post DOWN ngay và UP sau 40ms (không atomic).
final class EventTapReplayTimingTests: XCTestCase {
    func testDownIsImmediateAndUpIsDeferredBy40ms() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingPoster()
        let controller = makeEventTapController(scheduler: scheduler)
        controller.eventPoster = poster.post

        let down = try makeMouseEvent(.otherMouseDown)
        let up = try makeMouseEvent(.otherMouseUp)

        controller.eventInputNormalizer.postNativeClickTransaction(down: down, up: up)

        // DOWN phải đã post, UP chưa
        XCTAssertEqual(poster.posted.count, 1, "DOWN phải post ngay")
        let postedDown = poster.posted[0]
        XCTAssertEqual(postedDown.type, .otherMouseDown)

        // Tiến < 40ms → UP vẫn chưa đến
        scheduler.advance(by: 0.030)
        XCTAssertEqual(poster.posted.count, 1, "UP chưa được post trước 40ms")

        // Tiến qua 40ms → UP đến
        scheduler.advance(by: 0.015)
        XCTAssertEqual(poster.posted.count, 2, "UP phải post sau 40ms")
        let postedUp = poster.posted[1]
        XCTAssertEqual(postedUp.type, .otherMouseUp, "UP phải là mouseUp đúng loại")
    }

    func testDownAndUpAreNeverInSameBatch() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingPoster()
        let controller = makeEventTapController(scheduler: scheduler)
        controller.eventPoster = poster.post

        let down = try makeMouseEvent(.otherMouseDown)
        let up = try makeMouseEvent(.otherMouseUp)

        controller.eventInputNormalizer.postNativeClickTransaction(down: down, up: up)

        // Trước timer: chỉ 1 event (DOWN)
        let postedBeforeTimer = poster.posted.map(\.type)
        XCTAssertEqual(postedBeforeTimer.count, 1)
        XCTAssertEqual(postedBeforeTimer[0], .otherMouseDown, "batch đầu tiên chỉ có DOWN (I2)")

        scheduler.advance(by: 0.04)
        let postedAfterTimer = poster.posted.map(\.type)
        // Phần tử thứ 2 phải là UP
        XCTAssertEqual(postedAfterTimer[safe: 1], .otherMouseUp, "batch thứ 2 chỉ có UP (I2)")
    }
}

// MARK: - Item 3: Double-post guard

/// Item 3: nếu flushPendingReplayUps() đã post UP trước khi timer kích hoạt, UP không được post lần hai.
final class EventTapReplayDoublePostTests: XCTestCase {
    func testFlushBeforeTimerPostsExactlyOneUp() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingPoster()
        let controller = makeEventTapController(scheduler: scheduler)
        controller.eventPoster = poster.post

        let down = try makeMouseEvent(.otherMouseDown)
        let up = try makeMouseEvent(.otherMouseUp)

        controller.eventInputNormalizer.postNativeClickTransaction(down: down, up: up)
        // DOWN đã post
        XCTAssertEqual(poster.posted.count, 1)

        // Flush trước timer (simulate stop/reset)
        controller.eventInputNormalizer.flushPendingReplayUps()
        let countAfterFlush = poster.posted.count
        XCTAssertEqual(countAfterFlush, 2, "flush phải post UP một lần")
        XCTAssertEqual(poster.posted.last?.type, .otherMouseUp)

        // Timer kích hoạt sau flush → UP không được post lần hai
        scheduler.advance(by: 0.04)
        XCTAssertEqual(poster.posted.count, 2, "UP không được post lần hai sau flush (không double-post)")
    }

    func testNoFlushPostsExactlyOneUpAfterTimer() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingPoster()
        let controller = makeEventTapController(scheduler: scheduler)
        controller.eventPoster = poster.post

        let down = try makeMouseEvent(.otherMouseDown)
        let up = try makeMouseEvent(.otherMouseUp)

        controller.eventInputNormalizer.postNativeClickTransaction(down: down, up: up)
        XCTAssertEqual(poster.posted.count, 1)

        scheduler.advance(by: 0.04)
        XCTAssertEqual(poster.posted.count, 2, "UP phải post đúng 1 lần qua timer")
        XCTAssertEqual(poster.posted.last?.type, .otherMouseUp)
    }

    func testDownEqualsUpUsesCopyForUp() throws {
        // Nếu down === up (cùng object), transaction phải dùng copy để không bị type mutation ảnh hưởng DOWN.
        let scheduler = ManualScheduler()
        let poster = CapturingPoster()
        let controller = makeEventTapController(scheduler: scheduler)
        controller.eventPoster = poster.post

        let event = try makeMouseEvent(.otherMouseDown)
        // Truyền cùng object làm cả down và up
        controller.eventInputNormalizer.postNativeClickTransaction(down: event, up: event)

        // DOWN không được bị biến đổi thành otherMouseUp
        XCTAssertEqual(poster.posted[0].type, .otherMouseDown, "DOWN phải giữ nguyên type dù down === up")

        scheduler.advance(by: 0.04)
        XCTAssertEqual(poster.posted.count, 2)
        XCTAssertEqual(poster.posted[1].type, .otherMouseUp, "UP copy phải có type otherMouseUp")
    }
}

// MARK: - Array safe subscript

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
