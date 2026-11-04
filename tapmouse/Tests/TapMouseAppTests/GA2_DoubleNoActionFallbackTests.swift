import CoreGraphics
import Foundation
import TapMouseCore
import XCTest

// MARK: - GA2: double armed without double action → fallback to SINGLE (I4)

//
// Khi double click được arm (enabled=true) nhưng action = .noAction (không có executable action),
// UP2 trong cửa sổ double phải fallback về SINGLE thay vì nuốt click.
// - Nếu có single action → chạy single action một lần.
// - Nếu không có single action → post native DOWN ngay, UP sau nativeClickUpSplitDelay.
// - Nếu có double action thực sự → vẫn chạy double action bình thường.

private final class GA2StubActionRunner: ActionRunner {
    var ranActions: [UserAction] = []
    override func run(_ action: UserAction) {
        ranActions.append(action)
    }
}

private func ga2MouseEvent(type: CGEventType, location: CGPoint) throws -> CGEvent {
    try XCTUnwrap(
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: location, mouseButton: .right)
    )
}

/// Tạo settings với long hold luôn enabled+action để button luôn được handles().
/// Điều này cho phép test scenario double-armed-noAction mà không cần single action.
private func ga2MakeSettings(
    button: MouseButton = .right,
    singleEnabled: Bool = false,
    singleAction: UserAction? = nil,
    doubleEnabled: Bool = false,
    doubleAction: UserAction? = nil,
    anchorLongHold: Bool = false, // thêm longHold real action để handles() = true
    doubleClickWindowMS: Int = 320
) -> ButtonActionSettings {
    var settings = ButtonActionSettings()
    if singleEnabled {
        settings.upsertMapping(
            button: button, trigger: .singleClick,
            enabled: true, action: singleAction ?? .noAction
        )
    }
    if doubleEnabled {
        settings.upsertMapping(
            button: button, trigger: .doubleClick,
            enabled: true, action: doubleAction ?? .noAction
        )
    }
    if anchorLongHold {
        // longHold với action thực để hasActiveMapping() = true
        settings.upsertMapping(
            button: button, trigger: .longHold,
            enabled: true, action: UserAction.catalogAction(actionId: "ga2_anchor_hold")
        )
    }
    let timing = ButtonActionTiming(
        doubleClickWindowMS: doubleClickWindowMS,
        minimumDoubleClickIntervalMS: 0,
        longHoldDelayMS: 500
    )
    return ButtonActionSettings(profiles: settings.profiles, timing: timing)
}

final class GA2DoubleNoActionFallbackTests: XCTestCase {
    private let button = MouseButton.right
    private let pt = CGPoint(x: 100, y: 100)
    private let singleAction = UserAction.catalogAction(actionId: "ga2_single")
    private let doubleAction = UserAction.catalogAction(actionId: "ga2_double")

    private var scheduler: ManualScheduler!
    private var postedEvents: [CGEvent] = []
    private var stubRunner: GA2StubActionRunner!

    override func setUp() {
        super.setUp()
        scheduler = ManualScheduler()
        postedEvents = []
        stubRunner = GA2StubActionRunner()
    }

    private func makeRecognizer(settings: ButtonActionSettings) -> ButtonClickActionRecognizer {
        ButtonClickActionRecognizer(
            settings: settings,
            actionRunner: stubRunner,
            scheduler: scheduler,
            poster: { [weak self] event in self?.postedEvents.append(event) }
        )
    }

    private func downEvent() throws -> CGEvent {
        try ga2MouseEvent(type: .rightMouseDown, location: pt)
    }

    private func upEvent() throws -> CGEvent {
        try ga2MouseEvent(type: .rightMouseUp, location: pt)
    }

    // MARK: - (a) single assigned + double armed (no action) → fallback runs single once

    /// GA2a: down, up, down, up all inside window (no clock advance) →
    /// doubleClickAction == nil → fallback: run singleClickAction exactly once.
    func testGA2a_DoubleArmedNoActionSingleClickFallback() throws {
        // single có action thực (isActive=true); double enabled nhưng action=.noAction (isActive=false).
        let settings = ga2MakeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: true,
            doubleAction: nil, // .noAction → activeAction returns nil
            doubleClickWindowMS: 300
        )
        let recognizer = makeRecognizer(settings: settings)

        let dn1 = try downEvent()
        let up1 = try upEvent()
        let dn2 = try downEvent()
        let up2 = try upEvent()

        recognizer.buttonDown(button, event: dn1)
        recognizer.buttonUp(button, event: up1)

        // Double armed → CLICK_PENDING (pending single task)
        XCTAssertEqual(scheduler.pendingCount, 1, "GA2a: phải có CLICK_PENDING sau UP1")

        // DOWN2 trong window (không tiến clock)
        recognizer.buttonDown(button, event: dn2)
        // UP2: double detect, doubleClickAction == nil → fallback single
        recognizer.buttonUp(button, event: up2)
        etDrainMainQueue()

        XCTAssertEqual(
            stubRunner.ranActions.count, 1,
            "GA2a: fallback single phải chạy đúng một lần"
        )
        XCTAssertEqual(
            stubRunner.ranActions.first, singleAction,
            "GA2a: action phải là singleAction"
        )
        // Không có native click được post (action đã xử lý)
        XCTAssertEqual(postedEvents.count, 0, "GA2a: không post native click khi single action chạy")
    }

    // MARK: - (b) no single action + double armed (no action) → post native DOWN + UP

    /// GA2b: down, up, down, up inside window, no single action (singleClickAction=nil) →
    /// doubleClickAction == nil → post native DOWN ngay, UP sau nativeClickUpSplitDelay.
    /// Dùng anchorLongHold=true để button được handles() = true (có ít nhất 1 active mapping).
    func testGA2b_DoubleArmedNoActionNoSingleNativeClickPosted() throws {
        // double enabled + noAction (isDoubleArmed=true, activeAction(double)=nil)
        // single không có action (không set → activeAction(single)=nil)
        // longHold có action thực để handles() = true
        let settings = ga2MakeSettings(
            button: button,
            singleEnabled: false,
            doubleEnabled: true,
            doubleAction: nil, // .noAction
            anchorLongHold: true,
            doubleClickWindowMS: 300
        )
        let recognizer = makeRecognizer(settings: settings)

        let dn1 = try downEvent()
        let up1 = try upEvent()
        let dn2 = try downEvent()
        let up2 = try upEvent()

        recognizer.buttonDown(button, event: dn1)
        recognizer.buttonUp(button, event: up1)

        // Double armed → CLICK_PENDING
        XCTAssertEqual(scheduler.pendingCount, 1, "GA2b: phải có CLICK_PENDING sau UP1")

        recognizer.buttonDown(button, event: dn2)
        recognizer.buttonUp(button, event: up2)

        // DOWN phải post ngay (không qua scheduler)
        XCTAssertEqual(
            postedEvents.count, 1,
            "GA2b: native DOWN phải được post ngay sau UP2"
        )
        XCTAssertEqual(
            postedEvents.first?.type, .rightMouseDown,
            "GA2b: event đầu tiên phải là DOWN"
        )
        // UP chưa được post (đang hoãn)
        XCTAssertEqual(stubRunner.ranActions.count, 0, "GA2b: không có action runner gì chạy")

        // Advance đủ nativeClickUpSplitDelay → UP được post
        scheduler.advance(by: TapMouseConstants.nativeClickUpSplitDelay + 0.001)
        XCTAssertEqual(
            postedEvents.count, 2,
            "GA2b: UP phải được post sau nativeClickUpSplitDelay"
        )
        XCTAssertEqual(
            postedEvents.last?.type, .rightMouseUp,
            "GA2b: event thứ hai phải là UP"
        )
    }

    // MARK: - (c) double action assigned → runs double action, nothing else

    /// GA2c: double action thực sự → chạy double action một lần, không chạy single, không post native.
    func testGA2c_DoubleActionAssignedRunsDoubleOnly() throws {
        let settings = ga2MakeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: true,
            doubleAction: doubleAction, // action thực sự
            doubleClickWindowMS: 300
        )
        let recognizer = makeRecognizer(settings: settings)

        let dn1 = try downEvent()
        let up1 = try upEvent()
        let dn2 = try downEvent()
        let up2 = try upEvent()

        recognizer.buttonDown(button, event: dn1)
        recognizer.buttonUp(button, event: up1)
        recognizer.buttonDown(button, event: dn2)
        recognizer.buttonUp(button, event: up2)
        etDrainMainQueue()

        XCTAssertEqual(stubRunner.ranActions.count, 1, "GA2c: chỉ 1 action chạy")
        XCTAssertEqual(stubRunner.ranActions.first, doubleAction, "GA2c: phải là doubleAction")
        XCTAssertEqual(postedEvents.count, 0, "GA2c: không post native click khi double action chạy")
    }
}
