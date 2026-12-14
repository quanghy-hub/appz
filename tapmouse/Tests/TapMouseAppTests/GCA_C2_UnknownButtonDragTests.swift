import CoreGraphics
import Foundation
import TapMouseCore
import XCTest

// MARK: - GCA C2: unknown button dragged must pass through without affecting middle session

/// C2: handleDragged với buttonNumber không nhận ra (vd. 7) dùng ?? .middle
/// có thể claim session của .middle hoặc bị suppress sai.
/// Fix: nếu MouseButton(rawValue:) thất bại → pass through ngay (trả về event).
final class GCAC2UnknownButtonDragTests: XCTestCase {
    private var scheduler: ManualScheduler!
    private var poster: CapturingEventPoster!

    override func setUp() {
        super.setUp()
        scheduler = ManualScheduler()
        poster = CapturingEventPoster()
    }

    // C2: otherMouseDragged với buttonNumber=7 trong khi .middle có active session
    // phải pass through (không nuốt) và không làm thay đổi trạng thái .middle session.
    func testC2_unknownButtonDragged_passesThroughAndLeavesMiddleSessionUntouched() throws {
        // Tạo .middle session qua hold-combo
        let holdSettings = makeHoldSettings(button: .middle, enabled: true, tapActionDelayMS: 250)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        // DOWN .middle → tạo session
        let middleDown = try XCTUnwrap(makeMouseDown(.otherMouseDown, at: CGPoint(x: 100, y: 100), buttonNum: MouseButton.middle.rawValue))
        ctrl.handleForTesting(type: .otherMouseDown, event: middleDown)
        XCTAssertNotNil(ctrl.sessionCoordinator.activeSessions[.middle], "C2: .middle session phải được tạo")
        let sessionBefore = ctrl.sessionCoordinator.activeSessions[.middle]

        // otherMouseDragged với buttonNumber=7 (không tồn tại trong MouseButton)
        guard let dragEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: .otherMouseDragged,
            mouseCursorPosition: CGPoint(x: 110, y: 100),
            mouseButton: .center
        ) else {
            XCTFail("C2: không tạo được otherMouseDragged event")
            return
        }
        dragEvent.setIntegerValueField(.mouseEventButtonNumber, value: 7)

        let consumed = ctrl.handleForTesting(type: .otherMouseDragged, event: dragEvent)

        // Phải pass through (không bị nuốt)
        XCTAssertFalse(consumed, "C2: otherMouseDragged với buttonNumber=7 phải pass through")

        // .middle session phải không bị thay đổi
        guard let sessionAfter = ctrl.sessionCoordinator.activeSessions[.middle] else {
            XCTFail("C2: .middle session không được xóa bởi button-7 drag")
            return
        }
        XCTAssertTrue(sessionBefore === sessionAfter,
                      "C2: .middle session phải là cùng một object sau button-7 drag")
        XCTAssertFalse(sessionAfter.didDrag,
                       "C2: .middle session.didDrag không được set bởi button-7 drag")
        XCTAssertFalse(sessionAfter.dragForwarded,
                       "C2: .middle session.dragForwarded không được set bởi button-7 drag")
    }

    // C2: button-7 drag không có session nào liên quan cũng phải pass through
    func testC2_unknownButtonDragged_noSession_passesThrough() {
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        let ctrl = makeController(holdSettings: holdSettings, sessionScheduler: scheduler, poster: poster)

        guard let dragEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: .otherMouseDragged,
            mouseCursorPosition: CGPoint(x: 110, y: 100),
            mouseButton: .center
        ) else {
            XCTFail("C2: không tạo được otherMouseDragged event")
            return
        }
        dragEvent.setIntegerValueField(.mouseEventButtonNumber, value: 7)

        let consumed = ctrl.handleForTesting(type: .otherMouseDragged, event: dragEvent)
        XCTAssertFalse(consumed, "C2: button-7 drag không có session phải pass through")
    }
}
