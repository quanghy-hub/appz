import CoreGraphics
import Foundation
import TapMouseCore
import XCTest

// MARK: - Reproduction tests for B1 / B2 / B3

// Mỗi test có comment "BUG REPRO" nếu dùng để verify lỗi trước khi fix.
// Sau fix, tất cả phải PASS.

private final class BugStubActionRunner: ActionRunner {
    var ranActions: [UserAction] = []
    override func run(_ action: UserAction) {
        ranActions.append(action)
    }
}

private func bugMouseEvent(type: CGEventType, location: CGPoint) throws -> CGEvent {
    try XCTUnwrap(
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: location, mouseButton: .right)
    )
}

private func bugMakeSettings(
    button: MouseButton = .right,
    singleEnabled: Bool = false,
    singleAction: UserAction? = nil,
    doubleEnabled: Bool = false,
    doubleAction: UserAction? = nil,
    doubleClickWindowMS: Int = 320,
    minimumDoubleClickIntervalMS: Int = 0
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
    let timing = ButtonActionTiming(
        doubleClickWindowMS: doubleClickWindowMS,
        minimumDoubleClickIntervalMS: minimumDoubleClickIntervalMS,
        longHoldDelayMS: 500
    )
    return ButtonActionSettings(profiles: settings.profiles, timing: timing)
}

/// Clock có thể điều khiển trong test.
private final class ManualClock {
    private var _now: Date

    init(start: Date = Date(timeIntervalSince1970: 1000)) {
        _now = start
    }

    func now() -> Date {
        _now
    }

    func advance(by seconds: TimeInterval) {
        _now = _now.addingTimeInterval(seconds)
    }
}

final class ButtonClickActionRecognizerBugTests: XCTestCase {
    private let button = MouseButton.right
    private let pt = CGPoint(x: 100, y: 100)
    private let singleAction = UserAction.catalogAction(actionId: "bug_single")
    private let doubleAction = UserAction.catalogAction(actionId: "bug_double")

    private var scheduler: ManualScheduler!
    private var clock: ManualClock!
    private var postedEvents: [CGEvent] = []
    private var stubRunner: BugStubActionRunner!

    override func setUp() {
        super.setUp()
        scheduler = ManualScheduler()
        clock = ManualClock()
        postedEvents = []
        stubRunner = BugStubActionRunner()
    }

    private func makeRecognizer(settings: ButtonActionSettings) -> ButtonClickActionRecognizer {
        ButtonClickActionRecognizer(
            settings: settings,
            actionRunner: stubRunner,
            scheduler: scheduler,
            poster: { [weak self] event in self?.postedEvents.append(event) },
            clock: { [weak self] in self?.clock.now() ?? Date() }
        )
    }

    private func downEvent(at loc: CGPoint? = nil) throws -> CGEvent {
        try bugMouseEvent(type: .rightMouseDown, location: loc ?? pt)
    }

    private func upEvent(at loc: CGPoint? = nil) throws -> CGEvent {
        try bugMouseEvent(type: .rightMouseUp, location: loc ?? pt)
    }

    // MARK: - B1: second DOWN in window, UP held past t2 → double MUST still fire (không mất click 1)

    /// BUG REPRO B1: DOWN2 trong window, UP2 ngoài window → double click phải được nhận.
    /// Trước fix: check `now - firstClickUpDate <= doubleClickWindow` tại UP2 → fail vì UP2 ngoài window
    /// → double click bị reject và single click 1 đã bị cancel → cả hai bị mất hoặc single 2 fire thay thế.
    /// Sau fix: latch "second click started inside window" tại DOWN2 → UP2 resolve double bất kể thời điểm UP.
    func testB1_SecondDownInWindowUpOutsideWindowFiresDouble() throws {
        let settings = bugMakeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: true,
            doubleAction: doubleAction,
            doubleClickWindowMS: 300
        )
        let recognizer = makeRecognizer(settings: settings)

        let dn1 = try downEvent()
        let up1 = try upEvent()

        // Click 1: DOWN + UP tại t=0
        recognizer.buttonDown(button, event: dn1)
        recognizer.buttonUp(button, event: up1)
        // Có pending single click
        XCTAssertEqual(scheduler.pendingCount, 1, "Phải có pending single click sau UP1")

        // DOWN2 tại t=0.1s (trong window 0.3s) → cancel pending single, latch secondClickStartedInWindow
        clock.advance(by: 0.1)
        scheduler.advance(by: 0.1)
        let dn2 = try downEvent()
        recognizer.buttonDown(button, event: dn2)

        // Giữ DOWN2 đến t=0.4s (vượt qua t2=0.3s từ UP1), rồi mới UP2
        // Clock tiến thêm 0.3s → t=0.4s, vượt window
        clock.advance(by: 0.3)
        scheduler.advance(by: 0.3)
        let up2 = try upEvent()
        recognizer.buttonUp(button, event: up2)

        // Double click phải được fire (latch secondClickStartedInWindow=true tại DOWN2)
        etDrainMainQueue()
        XCTAssertTrue(
            stubRunner.ranActions.contains(doubleAction),
            "B1: DOWN2 trong window → double phải fire dù UP2 ngoài window"
        )
        // Single click 1 không được fire
        XCTAssertFalse(
            stubRunner.ranActions.contains(singleAction),
            "B1: single click 1 không được fire khi double đã chiếm"
        )
    }

    // MARK: - B2: double armed (enabled) nhưng không có action → phải chờ CLICK_PENDING rồi fallback single

    /// BUG REPRO B2: double enabled nhưng action = .noAction (isDoubleArmed = true, doubleClickAction = nil)
    /// I4: "Double ON → luôn vào CLICK_PENDING chờ t2; nếu 2 click mà không có action Double → fallback SINGLE".
    /// Trước fix: check `doubleClickAction != nil` tại line 158 → false → resolve ngay (không chờ window).
    /// Sau fix: check `isDoubleArmed(button:)` → true → schedule pending single, chờ window.
    func testB2_DoubleArmedNoActionWaitsInClickPending() throws {
        // double enabled nhưng action = .noAction
        let settings = bugMakeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: true,
            doubleAction: nil, // .noAction được dùng
            doubleClickWindowMS: 300
        )
        let recognizer = makeRecognizer(settings: settings)

        let dn = try downEvent()
        let up = try upEvent()

        recognizer.buttonDown(button, event: dn)
        recognizer.buttonUp(button, event: up)

        // Chưa hết window → phải chờ (CLICK_PENDING)
        XCTAssertEqual(
            scheduler.pendingCount, 1,
            "B2: double armed (enabled) → phải schedule pending single (CLICK_PENDING)"
        )
        XCTAssertEqual(stubRunner.ranActions.count, 0, "Chưa hết window → chưa chạy action gì")

        // Hết window → fallback single
        etAdvanceDrain(scheduler, by: 0.4)
        XCTAssertEqual(
            stubRunner.ranActions, [singleAction],
            "B2: hết window → fallback single action"
        )
    }

    /// B2 bổ sung: double armed (enabled, noAction) + single có action.
    /// Click 2 trong window → double action nil → fallback: single action phải chạy đúng một lần (I4).
    /// (Test này thay thế phiên bản cũ assert count==0, vốn encode behavior lỗi.)
    func testB2_DoubleArmedNoActionDoubleClickFallbackRunsSingle() throws {
        // single enabled và có action; double enabled nhưng action=.noAction
        let settings = bugMakeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: true,
            doubleAction: nil, // .noAction → activeAction(doubleClick) = nil
            doubleClickWindowMS: 300
        )
        let recognizer = makeRecognizer(settings: settings)

        let dn1 = try downEvent()
        let up1 = try upEvent()
        let dn2 = try downEvent()
        let up2 = try upEvent()

        recognizer.buttonDown(button, event: dn1)
        recognizer.buttonUp(button, event: up1)

        // Double armed → phải vào CLICK_PENDING
        XCTAssertEqual(scheduler.pendingCount, 1, "B2+: double armed → phải có CLICK_PENDING")

        // Click 2 trong window (không tiến clock, vẫn trong window)
        recognizer.buttonDown(button, event: dn2)
        recognizer.buttonUp(button, event: up2)
        etDrainMainQueue()

        // Double detect + doubleAction==nil → fallback SINGLE (I4): single action phải chạy
        XCTAssertEqual(
            stubRunner.ranActions.count, 1,
            "B2+: fallback single phải chạy đúng một lần"
        )
        XCTAssertEqual(
            stubRunner.ranActions.first, singleAction,
            "B2+: action phải là singleAction"
        )
    }

    // MARK: - B3: single-click-only button: bounce filter dùng firstClickUpDate sau reset

    /// BUG REPRO B3: button CHỈ có single click mapping (không có double).
    /// UP → `states[button] = ButtonState()` wipes firstClickUpDate → bounce filter không còn hoạt động.
    /// Sau fix: reset ButtonState nhưng giữ firstClickUpDate/firstClickUpLocation.
    /// Test: sau UP, DOWN trong minimumDoubleClickInterval tại cùng vị trí → phải bị bounce-suppress.
    func testB3_SingleOnlyButtonBounceFilterWorksAfterReset() throws {
        let settings = bugMakeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: false,
            minimumDoubleClickIntervalMS: 80 // 80ms bounce window
        )
        let recognizer = makeRecognizer(settings: settings)

        let dn1 = try downEvent(at: pt)
        let up1 = try upEvent(at: pt)

        // Click 1: Down+Up → resolve single ngay (không có double mapping)
        recognizer.buttonDown(button, event: dn1)
        recognizer.buttonUp(button, event: up1)
        // Single không có double → resolve ngay (MainQueue.async)
        etDrainMainQueue()
        XCTAssertEqual(stubRunner.ranActions.count, 1, "Single click phải chạy")

        // Ngay sau đó (< 80ms) và tại cùng vị trí → DOWN thứ 2 phải bị bounce-suppress
        let dn2 = try downEvent(at: pt) // vị trí giống hệt → distance = 0 ≤ 4pt
        let wasHandled = recognizer.buttonDown(button, event: dn2)

        // isIgnoringBouncePress = true → buttonDown vẫn return true (suppress silently)
        XCTAssertTrue(wasHandled, "buttonDown vẫn return true khi bounce-suppress")

        // UP2 bị suppress → không fire thêm action nào
        let up2 = try upEvent(at: pt)
        recognizer.buttonUp(button, event: up2)
        etDrainMainQueue()

        XCTAssertEqual(
            stubRunner.ranActions.count, 1,
            "B3: bounce DOWN2 bị suppress → không fire action thứ 2"
        )
    }

    /// B3 bổ sung: sau thời gian > minimumDoubleClickInterval, bounce filter không còn áp dụng.
    func testB3_SingleOnlyButtonBounceExpires() throws {
        let settings = bugMakeSettings(
            button: button,
            singleEnabled: true,
            singleAction: singleAction,
            doubleEnabled: false,
            minimumDoubleClickIntervalMS: 80
        )
        let recognizer = makeRecognizer(settings: settings)

        let dn1 = try downEvent(at: pt)
        let up1 = try upEvent(at: pt)

        recognizer.buttonDown(button, event: dn1)
        recognizer.buttonUp(button, event: up1)
        etDrainMainQueue()
        XCTAssertEqual(stubRunner.ranActions.count, 1)

        // Advance clock qua bounce window (> 80ms) → DOWN thứ 2 KHÔNG bị suppress
        clock.advance(by: 0.09) // 90ms > 80ms

        let dn2 = try downEvent(at: pt)
        let up2 = try upEvent(at: pt)
        recognizer.buttonDown(button, event: dn2)
        recognizer.buttonUp(button, event: up2)
        etDrainMainQueue()

        XCTAssertEqual(
            stubRunner.ranActions.count, 2,
            "B3: sau bounce window, click thứ 2 phải chạy bình thường"
        )
    }
}
