import CoreGraphics
import Foundation
import TapMouseCore
import XCTest

// MARK: - Stubs dùng trong test

/// ActionRunner giả: ghi lại action đã chạy, không cần host app.
private final class StubActionRunner: ActionRunner {
    var ranActions: [UserAction] = []

    override func run(_ action: UserAction) {
        ranActions.append(action)
    }
}

// MARK: - Helpers

/// Tạo CGEvent chuột phải (right mouse down/up) tại vị trí cho trước.
private func mouseEvent(type: CGEventType, location: CGPoint) -> CGEvent {
    // Nguồn nil hợp lệ trong test; CGEvent không fail ở đây.
    // swiftlint:disable:next force_unwrapping
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: location, mouseButton: .right)!
}

/// Chạy main run loop một vòng ngắn để xả MainQueue.async.
private func drainMainQueue() {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
}

/// Advance scheduler rồi drain main queue để action qua MainQueue.async cũng chạy được.
private func advanceAndDrain(_ scheduler: ManualScheduler, by interval: TimeInterval = 1.0) {
    scheduler.advance(by: interval)
    drainMainQueue()
}

/// Tạo ButtonActionSettings với các trigger được bật theo tham số.
private func makeSettings(
    button: MouseButton = .right,
    singleEnabled: Bool = false,
    singleAction: UserAction? = nil,
    doubleEnabled: Bool = false,
    doubleAction: UserAction? = nil,
    longHoldEnabled: Bool = false,
    longHoldAction: UserAction? = nil,
    doubleClickWindowMS: Int = 320,
    minimumDoubleClickIntervalMS: Int = 0,
    longHoldDelayMS: Int = 500
) -> ButtonActionSettings {
    var settings = ButtonActionSettings()
    if singleEnabled {
        settings.upsertMapping(button: button, trigger: .singleClick, enabled: true, action: singleAction ?? .noAction)
    }
    if doubleEnabled {
        settings.upsertMapping(button: button, trigger: .doubleClick, enabled: true, action: doubleAction ?? .noAction)
    }
    if longHoldEnabled {
        settings.upsertMapping(
            button: button,
            trigger: .longHold,
            enabled: true,
            action: longHoldAction ?? .noAction
        )
    }
    let timing = ButtonActionTiming(
        doubleClickWindowMS: doubleClickWindowMS,
        minimumDoubleClickIntervalMS: minimumDoubleClickIntervalMS,
        longHoldDelayMS: longHoldDelayMS
    )
    return ButtonActionSettings(profiles: settings.profiles, timing: timing)
}

// MARK: - Test suite

/// Kiểm tra ButtonClickActionRecognizer với ManualScheduler để điều khiển thời gian.
/// Toàn bộ chạy trên main thread (event tap gắn vào main run loop).
final class ButtonClickActionRecognizerTests: XCTestCase {
    private let button = MouseButton.right
    private let origin = CGPoint(x: 100, y: 100)
    private let singleAction = UserAction.catalogAction(actionId: "single_test")
    private let doubleAction = UserAction.catalogAction(actionId: "double_test")
    private let longHoldAction = UserAction.catalogAction(actionId: "longhold_test")

    private var scheduler: ManualScheduler!
    /// Danh sách các CGEvent đã được post qua poster (từng event riêng lẻ).
    private var postedEvents: [CGEvent] = []
    private var stubRunner: StubActionRunner!
    private var recognizer: ButtonClickActionRecognizer!

    override func setUp() {
        super.setUp()
        scheduler = ManualScheduler()
        postedEvents = []
        stubRunner = StubActionRunner()
    }

    private func makeRecognizer(settings: ButtonActionSettings) -> ButtonClickActionRecognizer {
        ButtonClickActionRecognizer(
            settings: settings,
            actionRunner: stubRunner,
            scheduler: scheduler,
            poster: { [weak self] event in
                self?.postedEvents.append(event)
            }
        )
    }

    private func downEvent(at pt: CGPoint = CGPoint(x: 100, y: 100)) -> CGEvent {
        mouseEvent(type: .rightMouseDown, location: pt)
    }

    private func upEvent(at pt: CGPoint = CGPoint(x: 100, y: 100)) -> CGEvent {
        mouseEvent(type: .rightMouseUp, location: pt)
    }

    // MARK: - Item 2: isDragRelease dùng dragActivationDistance (10pt)

    /// Jitter 5pt giữa DOWN và UP → phải vẫn là click (không phải drag release).
    /// Trước fix: so ngưỡng 4pt → 5pt > 4pt → drag → cancel double click window.
    /// Sau fix: so ngưỡng 10pt → 5pt < 10pt → không phải drag → pending double window.
    func testSmallJitter5ptStaysClick() {
        let settings = makeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: true,
            doubleAction: doubleAction
        )
        recognizer = makeRecognizer(settings: settings)

        let dn = downEvent(at: CGPoint(x: 100, y: 100))
        let up = upEvent(at: CGPoint(x: 105, y: 100)) // jitter 5pt

        XCTAssertTrue(recognizer.buttonDown(button, event: dn))
        XCTAssertTrue(recognizer.buttonUp(button, event: up))

        // Vì doubleEnabled, UP phải schedule pending single click (chờ double window).
        XCTAssertEqual(scheduler.pendingCount, 1, "5pt jitter không phải drag → phải chờ double window")
        // Chưa hết window → chưa chạy action gì.
        XCTAssertEqual(stubRunner.ranActions.count, 0)

        // Advance qua double window → single click phải chạy.
        advanceAndDrain(scheduler, by: 0.4)
        XCTAssertEqual(stubRunner.ranActions.count, 1)
        XCTAssertEqual(stubRunner.ranActions.first, singleAction)
    }

    /// Jitter 9pt → vẫn là click (< dragActivationDistance 10pt).
    func testJitter9ptStaysClick() {
        let settings = makeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: true,
            doubleAction: doubleAction
        )
        recognizer = makeRecognizer(settings: settings)

        let dn = downEvent(at: CGPoint(x: 100, y: 100))
        let up = upEvent(at: CGPoint(x: 109, y: 100)) // 9pt

        XCTAssertTrue(recognizer.buttonDown(button, event: dn))
        XCTAssertTrue(recognizer.buttonUp(button, event: up))

        XCTAssertEqual(scheduler.pendingCount, 1, "9pt < 10pt → không phải drag → pending")
    }

    /// 12pt movement giữa DOWN và UP → phải là drag release.
    func testLargeMovement12ptIsDragRelease() {
        let settings = makeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: true,
            doubleAction: doubleAction
        )
        recognizer = makeRecognizer(settings: settings)

        let dn = downEvent(at: CGPoint(x: 100, y: 100))
        let up = upEvent(at: CGPoint(x: 112, y: 100)) // 12pt → drag

        XCTAssertTrue(recognizer.buttonDown(button, event: dn))
        XCTAssertTrue(recognizer.buttonUp(button, event: up))

        // isDrag → không set firstClickUpDate → schedule KHÔNG có pending timer.
        XCTAssertEqual(scheduler.pendingCount, 0, "12pt ≥ 10pt → drag → resolve ngay, không pending")

        // SingleAction chạy ngay qua MainQueue.async → cần drain.
        drainMainQueue()
        XCTAssertEqual(stubRunner.ranActions.count, 1, "12pt là drag → resolve ngay")
        XCTAssertEqual(stubRunner.ranActions.first, singleAction)
    }

    /// Ngưỡng chính xác 10pt → drag (≥ dragActivationDistance).
    func testExactDragActivationDistance10ptIsDrag() {
        let settings = makeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: true,
            doubleAction: doubleAction
        )
        recognizer = makeRecognizer(settings: settings)

        let dn = downEvent(at: CGPoint(x: 100, y: 100))
        let up = upEvent(at: CGPoint(x: 110, y: 100)) // chính xác 10pt

        XCTAssertTrue(recognizer.buttonDown(button, event: dn))
        XCTAssertTrue(recognizer.buttonUp(button, event: up))

        // ≥ 10pt → drag → không pending
        XCTAssertEqual(scheduler.pendingCount, 0, "10pt ≥ dragActivationDistance → drag")
        drainMainQueue()
        XCTAssertEqual(stubRunner.ranActions.count, 1)
    }

    // MARK: - Item 3: Double click DOWN trong window

    /// DOWN2 trong window → hủy pendingSingleClick và giữ firstClickUpDate cho double click.
    /// Đây là luồng đúng: DOWN2+UP2 trong window → double click được detect chính xác.
    func testDoubleClickDownCancelsPendingSingleCorrectly() {
        let settings = makeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: true,
            doubleAction: doubleAction,
            doubleClickWindowMS: 320
        )
        recognizer = makeRecognizer(settings: settings)

        let pt = CGPoint(x: 100, y: 100)

        // Click 1: DOWN + UP → set firstClickUpDate, schedule pendingSingleClick.
        XCTAssertTrue(recognizer.buttonDown(button, event: downEvent(at: pt)))
        XCTAssertTrue(recognizer.buttonUp(button, event: upEvent(at: pt)))
        XCTAssertEqual(scheduler.pendingCount, 1, "Phải có 1 pending single click")

        // Click 2: DOWN2 trong window → hủy pendingSingleClick, giữ firstClickUpDate.
        scheduler.advance(by: 0.05)
        XCTAssertTrue(recognizer.buttonDown(button, event: downEvent(at: pt)))
        XCTAssertEqual(scheduler.pendingCount, 0, "pendingSingleClick phải đã hủy")

        // UP2 trong window → double click được detect (firstClickUpDate vẫn còn cho mục đích này).
        XCTAssertTrue(recognizer.buttonUp(button, event: upEvent(at: pt)))
        drainMainQueue()
        XCTAssertTrue(
            stubRunner.ranActions.contains(doubleAction),
            "DOWN2+UP2 trong window → double click phải được detect"
        )
        XCTAssertFalse(
            stubRunner.ranActions.contains(singleAction),
            "Double click đã chiếm cú bấm → single action không chạy"
        )
    }

    // MARK: - F1/F2: poster single-event, kiểm tra không double DOWN/UP

    /// F1: Native click posts đúng một DOWN ngay lập tức, sau đó đúng một UP sau nativeClickUpSplitDelay.
    /// Không bao giờ post cả hai trong cùng một lần advance.
    func testNativeClickPostsExactlyOneDownThenOneUp() {
        let settings = makeSettings(
            button: button,
            doubleEnabled: true,
            doubleAction: doubleAction,
            doubleClickWindowMS: 300
        )
        recognizer = makeRecognizer(settings: settings)

        let pt = CGPoint(x: 100, y: 100)
        XCTAssertTrue(recognizer.buttonDown(button, event: downEvent(at: pt)))
        XCTAssertTrue(recognizer.buttonUp(button, event: upEvent(at: pt)))

        // Chưa advance qua double window → chưa post gì.
        XCTAssertEqual(postedEvents.count, 0, "Chưa post gì trước khi double window hết")

        // Advance đúng qua double window (0.001s vừa đủ) → postNativeClick → DOWN post ngay.
        // UP được schedule tại 0.3 + 0.04 = 0.34s.
        scheduler.advance(by: 0.301)
        XCTAssertEqual(postedEvents.count, 1, "Phải có đúng 1 DOWN ngay sau double window")
        XCTAssertEqual(postedEvents.first?.type, .rightMouseDown)

        // Advance thêm 0.03s (now=0.331) < 0.34 → UP vẫn hoãn.
        scheduler.advance(by: 0.03)
        XCTAssertEqual(postedEvents.count, 1, "UP chưa được post trước khi đủ nativeClickUpSplitDelay")

        // Advance thêm 0.015s (now=0.346) > 0.34 → UP post.
        scheduler.advance(by: 0.015)
        XCTAssertEqual(postedEvents.count, 2, "Phải có đúng 1 DOWN + 1 UP")
        XCTAssertEqual(postedEvents.last?.type, .rightMouseUp)
    }

    /// F2a: cancel() giữa DOWN và UP hoãn → UP được post đúng một lần ngay lập tức,
    /// timer sau đó không post lại UP lần nữa.
    func testCancelBetweenDownAndUpPostsUpOnceNoDouble() {
        let settings = makeSettings(
            button: button,
            doubleEnabled: true,
            doubleAction: doubleAction,
            doubleClickWindowMS: 300
        )
        recognizer = makeRecognizer(settings: settings)

        let pt = CGPoint(x: 100, y: 100)
        XCTAssertTrue(recognizer.buttonDown(button, event: downEvent(at: pt)))
        XCTAssertTrue(recognizer.buttonUp(button, event: upEvent(at: pt)))

        // Advance qua double window → DOWN post ngay, UP pending.
        scheduler.advance(by: 0.31)
        XCTAssertEqual(postedEvents.count, 1, "Chỉ DOWN được post")

        // Cancel trước khi UP được post → UP được flush ngay.
        recognizer.cancel(button: button)
        XCTAssertEqual(postedEvents.count, 2, "Cancel phải flush UP ngay (DOWN + UP = 2)")

        // Timer chạy → không post thêm UP.
        scheduler.advance(by: TapMouseConstants.nativeClickUpSplitDelay + 0.01)
        XCTAssertEqual(postedEvents.count, 2, "Timer sau cancel không được post UP lần nữa")
    }

    /// F2b: không cancel → UP được post đúng một lần (không bị double).
    func testNativeClickUpPostedExactlyOnceNoCancel() {
        let settings = makeSettings(
            button: button,
            doubleEnabled: true,
            doubleAction: doubleAction,
            doubleClickWindowMS: 300
        )
        recognizer = makeRecognizer(settings: settings)

        let pt = CGPoint(x: 100, y: 100)
        XCTAssertTrue(recognizer.buttonDown(button, event: downEvent(at: pt)))
        XCTAssertTrue(recognizer.buttonUp(button, event: upEvent(at: pt)))

        // Advance đủ qua cả double window + nativeClickUpSplitDelay.
        scheduler.advance(by: 0.31)
        scheduler.advance(by: TapMouseConstants.nativeClickUpSplitDelay + 0.01)
        XCTAssertEqual(postedEvents.count, 2, "Chỉ 1 DOWN + 1 UP, không duplicate")
    }

    // MARK: - Item 1: UP được hoãn bởi scheduler, postNativeClick dùng poster injectable

    /// Native replay: DOWN post ngay (qua poster), UP được hoãn 40ms qua scheduler.
    func testNativeClickUpIsDeferredByScheduler() {
        let settings = makeSettings(
            button: button,
            doubleEnabled: true,
            doubleAction: doubleAction,
            doubleClickWindowMS: 320
        )
        recognizer = makeRecognizer(settings: settings)

        let pt = CGPoint(x: 100, y: 100)
        let dn = downEvent(at: pt)
        let up = upEvent(at: pt)

        XCTAssertTrue(recognizer.buttonDown(button, event: dn))
        XCTAssertTrue(recognizer.buttonUp(button, event: up))

        // Có double window → pending single (scheduler có 1 task).
        XCTAssertEqual(scheduler.pendingCount, 1)
        XCTAssertEqual(postedEvents.count, 0, "Chưa post gì")

        // Advance qua double window → postNativeClick: DOWN post ngay.
        scheduler.advance(by: 0.35)
        XCTAssertEqual(postedEvents.count, 1, "DOWN được post ngay sau double window")

        // UP vẫn hoãn.
        XCTAssertEqual(postedEvents.count, 1, "UP vẫn hoãn sau double window expire")

        // Advance thêm 40ms → UP được post.
        scheduler.advance(by: TapMouseConstants.nativeClickUpSplitDelay + 0.001)
        XCTAssertEqual(postedEvents.count, 2, "Sau 40ms, UP poster phải được gọi")
    }

    /// Cancel giữa DOWN và UP hoãn → phải flush UP ngay, không để DOWN mồ côi.
    func testCancelMidwayFlushesOrphanDown() {
        let settings = makeSettings(
            button: button,
            doubleEnabled: true,
            doubleAction: doubleAction,
            doubleClickWindowMS: 320
        )
        recognizer = makeRecognizer(settings: settings)

        let pt = CGPoint(x: 100, y: 100)

        XCTAssertTrue(recognizer.buttonDown(button, event: downEvent(at: pt)))
        XCTAssertTrue(recognizer.buttonUp(button, event: upEvent(at: pt)))
        scheduler.advance(by: 0.35) // past double window → DOWN posted, UP pending

        XCTAssertEqual(postedEvents.count, 1, "Chỉ DOWN được post, UP đang hoãn 40ms")

        recognizer.cancel(button: button)
        XCTAssertEqual(postedEvents.count, 2, "Cancel phải flush UP ngay để không để DOWN mồ côi")
    }

    // MARK: - Item 4: Các kịch bản cơ bản với ManualScheduler

    /// Single click khi không có doubleClick mapping → resolve ngay.
    func testSingleClickNoDoubleMapping() {
        let settings = makeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction
        )
        recognizer = makeRecognizer(settings: settings)

        let pt = CGPoint(x: 100, y: 100)
        XCTAssertTrue(recognizer.buttonDown(button, event: downEvent(at: pt)))
        XCTAssertTrue(recognizer.buttonUp(button, event: upEvent(at: pt)))

        // Không có double → else branch → MainQueue.async → cần drain.
        drainMainQueue()
        XCTAssertEqual(stubRunner.ranActions, [singleAction])
    }

    /// Single click khi có doubleClick mapping → phải chờ double window.
    func testSingleClickWithDoubleWindowDelay() {
        let settings = makeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: true,
            doubleAction: doubleAction,
            doubleClickWindowMS: 300
        )
        recognizer = makeRecognizer(settings: settings)

        let pt = CGPoint(x: 100, y: 100)
        XCTAssertTrue(recognizer.buttonDown(button, event: downEvent(at: pt)))
        XCTAssertTrue(recognizer.buttonUp(button, event: upEvent(at: pt)))

        // Chưa hết window.
        scheduler.advance(by: 0.1)
        XCTAssertEqual(stubRunner.ranActions.count, 0, "Chưa hết double window")

        // Hết window → single click.
        advanceAndDrain(scheduler, by: 0.25)
        XCTAssertEqual(stubRunner.ranActions, [singleAction])
    }

    /// Double click trong double window.
    func testDoubleClickInWindow() {
        let settings = makeSettings(
            button: button,
            doubleEnabled: true,
            doubleAction: doubleAction,
            doubleClickWindowMS: 300
        )
        recognizer = makeRecognizer(settings: settings)

        let pt = CGPoint(x: 100, y: 100)

        // Click 1.
        XCTAssertTrue(recognizer.buttonDown(button, event: downEvent(at: pt)))
        XCTAssertTrue(recognizer.buttonUp(button, event: upEvent(at: pt)))

        // Click 2 trong double window.
        scheduler.advance(by: 0.1)
        XCTAssertTrue(recognizer.buttonDown(button, event: downEvent(at: pt)))
        XCTAssertTrue(recognizer.buttonUp(button, event: upEvent(at: pt)))

        // Double click → MainQueue.async.
        drainMainQueue()
        XCTAssertEqual(stubRunner.ranActions, [doubleAction])
    }

    /// Long hold: giữ đủ longHoldDelay → longHoldAction chạy.
    func testLongHoldFiresAfterDelay() {
        let settings = makeSettings(
            button: button,
            longHoldEnabled: true,
            longHoldAction: longHoldAction,
            longHoldDelayMS: 500
        )
        recognizer = makeRecognizer(settings: settings)

        let pt = CGPoint(x: 100, y: 100)
        XCTAssertTrue(recognizer.buttonDown(button, event: downEvent(at: pt)))

        // Chưa đủ 500ms.
        scheduler.advance(by: 0.4)
        XCTAssertEqual(stubRunner.ranActions.count, 0, "Chưa đủ 500ms")

        // Hết 500ms → longHold (gọi trực tiếp, không qua MainQueue).
        scheduler.advance(by: 0.15)
        XCTAssertEqual(stubRunner.ranActions, [longHoldAction])
    }

    /// Cancel giữa DOWN và pending single click → không action nào chạy.
    func testCancelClearsPendingSingleClick() {
        let settings = makeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: true,
            doubleAction: doubleAction
        )
        recognizer = makeRecognizer(settings: settings)

        let pt = CGPoint(x: 100, y: 100)
        XCTAssertTrue(recognizer.buttonDown(button, event: downEvent(at: pt)))
        XCTAssertTrue(recognizer.buttonUp(button, event: upEvent(at: pt)))
        XCTAssertEqual(scheduler.pendingCount, 1, "Có pending single click")

        recognizer.cancel(button: button)
        advanceAndDrain(scheduler, by: 1.0)
        XCTAssertEqual(stubRunner.ranActions.count, 0, "Cancel phải hủy pending single click")
    }

    /// Native replay: UP hoãn đúng nativeClickUpSplitDelay trước khi poster được gọi.
    func testNativeReplayUpDeferredByNativeClickUpSplitDelay() {
        let settings = makeSettings(
            button: button,
            doubleEnabled: true,
            doubleAction: doubleAction,
            doubleClickWindowMS: 300
        )
        recognizer = makeRecognizer(settings: settings)

        let pt = CGPoint(x: 100, y: 100)
        XCTAssertTrue(recognizer.buttonDown(button, event: downEvent(at: pt)))
        XCTAssertTrue(recognizer.buttonUp(button, event: upEvent(at: pt)))

        // Past double window: DOWN posted (1 event), UP pending.
        scheduler.advance(by: 0.301)
        XCTAssertEqual(postedEvents.count, 1, "DOWN được post ngay, UP vẫn pending")

        // Chưa đủ 40ms.
        scheduler.advance(by: TapMouseConstants.nativeClickUpSplitDelay - 0.002)
        XCTAssertEqual(postedEvents.count, 1, "Chưa đủ 40ms → chưa post UP")

        // Đủ 40ms → UP được post.
        scheduler.advance(by: 0.003)
        XCTAssertEqual(postedEvents.count, 2, "Đủ 40ms → UP được post")
    }
}
