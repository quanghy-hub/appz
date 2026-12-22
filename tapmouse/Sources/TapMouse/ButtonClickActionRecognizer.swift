import ApplicationServices
import AppzFoundation
import Foundation
import TapMouseCore

/// Nhận dạng click đơn / double / long hold cho một nút chuột.
///
/// **Main thread only**: event tap gắn vào main run loop; mọi lời gọi vào class này
/// và mọi callback của Scheduler đều chạy trên main thread.
/// Không thêm lock — không có data race (đã xác nhận khi review).
final class ButtonClickActionRecognizer {
    private struct ButtonState {
        var isDown = false
        var downLocation: CGPoint?
        var downDate: Date?
        var firstClickPressDuration: TimeInterval?
        var firstClickUpDate: Date?
        var firstClickUpLocation: CGPoint?
        /// true khi DOWN thứ hai bắt đầu trong cửa sổ double click (I4/B1).
        /// Dùng để resolve double tại UP2 bất kể UP2 đến sau khi cửa sổ đã hết.
        var secondClickStartedInWindow = false
        var longHoldFired = false
        var isSuppressed = false
        var isIgnoringBouncePress = false
        var pendingLongHold: ScheduledTask?
        var pendingSingleClick: ScheduledTask?
        var nativeDownEvent: CGEvent?
        var nativeUpEvent: CGEvent?
        var defersLongHoldForCombo = false
    }

    private var settings: ButtonActionSettings
    private let actionRunner: ActionRunner
    private let scheduler: Scheduler
    /// Poster dùng để post một CGEvent native (DOWN hoặc UP).
    /// Default = post thật vào .cgSessionEventTap; có thể thay thế trong test.
    private let poster: (CGEvent) -> Void
    /// Clock dùng để lấy thời gian hiện tại; có thể inject trong test để kiểm soát thời gian.
    private let clock: () -> Date

    /// Theo dõi UP đang hoãn theo từng button để cancel() có thể flush mà không bị ảnh hưởng
    /// bởi states[button] = ButtonState() reset.
    private var pendingNativeClickUps: [MouseButton: CGEvent] = [:]

    private var states: [MouseButton: ButtonState] = [:]

    var doubleClickWindow: TimeInterval {
        settings.timing.doubleClickWindow
    }

    var minimumDoubleClickInterval: TimeInterval {
        settings.timing.minimumDoubleClickInterval
    }

    var maximumBouncePressDuration: TimeInterval {
        settings.timing.maximumBouncePressDuration
    }

    var longHoldDelay: TimeInterval {
        settings.timing.longHoldDelay
    }

    private let maximumBounceDistance: CGFloat = .init(TapMouseConstants.maximumBounceDistance)
    /// Ngưỡng di chuyển để xác định drag release (I3/I7).
    private let dragActivationDistance: CGFloat = .init(TapMouseConstants.dragActivationDistance)

    init(
        settings: ButtonActionSettings,
        actionRunner: ActionRunner,
        scheduler: Scheduler = MainQueueScheduler.shared,
        poster: ((CGEvent) -> Void)? = nil,
        clock: (() -> Date)? = nil
    ) {
        self.settings = settings
        self.actionRunner = actionRunner
        self.scheduler = scheduler
        self.poster = poster ?? { $0.post(tap: PressLedger.syntheticPostTarget) }
        self.clock = clock ?? { Date() }
    }

    func updateSettings(_ settings: ButtonActionSettings) {
        self.settings = settings
    }

    func buttonDown(_ button: MouseButton, event: CGEvent, defersLongHoldForCombo: Bool = false) -> Bool {
        guard hasActiveMapping(for: button) else {
            cancel(button: button)
            return false
        }

        var state = states[button] ?? ButtonState()
        if shouldIgnoreBouncePress(state: state, event: event) {
            state.isDown = true
            state.isIgnoringBouncePress = true
            states[button] = state
            return true
        }

        if let firstUpDate = state.firstClickUpDate {
            state.pendingSingleClick?.cancel()
            state.pendingSingleClick = nil
            // Latch xem DOWN2 có bắt đầu trong cửa sổ double click không (B1 / I4).
            // Chỉ latch khi double được arm (enabled), nếu không button single-only
            // sẽ thấy secondClickStartedInWindow=true và resolve sai thành double (B3).
            let inWindow = isDoubleArmed(button: button)
                && clock().timeIntervalSince(firstUpDate) <= doubleClickWindow
            state.secondClickStartedInWindow = inWindow
        }

        state.isDown = true
        state.downLocation = event.location
        state.downDate = clock()
        state.longHoldFired = false
        state.isSuppressed = false
        state.isIgnoringBouncePress = false
        state.nativeDownEvent = event.copy()
        state.nativeUpEvent = nil
        state.defersLongHoldForCombo = defersLongHoldForCombo

        if activeAction(button: button, trigger: .longHold) != nil {
            state.pendingLongHold?.cancel()
            state.pendingLongHold = scheduler.schedule(after: longHoldDelay) { [weak self] in
                self?.fireLongHoldIfStillDown(button)
            }
        }

        states[button] = state
        return true
    }

    func buttonUp(_ button: MouseButton, event: CGEvent) -> Bool {
        guard hasActiveMapping(for: button) else {
            cancel(button: button)
            return false
        }

        var state = states[button] ?? ButtonState()
        state.isDown = false

        if state.isIgnoringBouncePress {
            state.isIgnoringBouncePress = false
            states[button] = state
            return true
        }

        state.nativeUpEvent = event.copy()
        state.pendingLongHold?.cancel()
        state.pendingLongHold = nil

        guard !state.longHoldFired, !state.isSuppressed else {
            states[button] = ButtonState()
            return true
        }

        let doubleClickAction = activeAction(button: button, trigger: .doubleClick)
        let singleClickAction = activeAction(button: button, trigger: .singleClick)

        let isDrag = isDragRelease(state, at: event.location)

        if !isDrag,
           state.firstClickUpDate != nil,
           state.secondClickStartedInWindow
        {
            resolveSecondClickRelease(
                button: button,
                state: &state,
                doubleClickAction: doubleClickAction,
                singleClickAction: singleClickAction
            )
            return true
        }

        resolveFirstClickRelease(
            button: button,
            event: event,
            state: &state,
            isDrag: isDrag,
            singleClickAction: singleClickAction
        )
        return true
    }

    private func resolveSecondClickRelease(
        button: MouseButton,
        state: inout ButtonState,
        doubleClickAction: UserAction?,
        singleClickAction: UserAction?
    ) {
        // Lưu lại native events TRƯỚC khi reset state (cần cho fallback native click bên dưới).
        let capturedDown = state.nativeDownEvent
        let capturedUp = state.nativeUpEvent
        state.pendingSingleClick?.cancel()
        states[button] = ButtonState()
        // #17: single Core click resolution (I4 fallback included).
        switch PressGestureExclusion.resolutionAfterDoubleClick(
            hasDoubleAction: doubleClickAction != nil,
            hasSingleAction: singleClickAction != nil
        ) {
        case .runDoubleAction:
            if let doubleClickAction {
                MainQueue.async { [weak self] in self?.actionRunner.run(doubleClickAction) }
            }
        case .runSingleAction:
            if let singleClickAction {
                MainQueue.async { [weak self] in self?.actionRunner.run(singleClickAction) }
            }
        case .replayNativeClick, .waitForSecondClick:
            postNativeClick(button: button, down: capturedDown, up: capturedUp)
        }
    }

    private func resolveFirstClickRelease(
        button: MouseButton,
        event: CGEvent,
        state: inout ButtonState,
        isDrag: Bool,
        singleClickAction: UserAction?
    ) {
        state.firstClickUpDate = isDrag ? nil : clock()
        state.firstClickUpLocation = isDrag ? nil : event.location
        state.firstClickPressDuration = isDrag ? nil : state.downDate.map { clock().timeIntervalSince($0) }
        state.secondClickStartedInWindow = false
        if !isDrag, isDoubleArmed(button: button) {
            // Chờ hết cửa sổ double-click: chạy single nếu có gán, không thì phát lại click gốc.
            let task = scheduler.schedule(after: doubleClickWindow) { [weak self] in
                if let singleClickAction {
                    self?.fireSingleClick(button: button, action: singleClickAction)
                } else {
                    self?.replayNativeSingleClickIfStillPending(button)
                }
            }
            state.pendingSingleClick?.cancel()
            state.pendingSingleClick = task
            states[button] = state
        } else {
            // Reset state nhưng giữ firstClickUpDate/firstClickUpLocation để bounce filter
            // vẫn hoạt động cho lần bấm tiếp theo (B3).
            var freshState = ButtonState()
            freshState.firstClickUpDate = isDrag ? nil : state.firstClickUpDate
            freshState.firstClickUpLocation = isDrag ? nil : state.firstClickUpLocation
            freshState.firstClickPressDuration = isDrag ? nil : state.firstClickPressDuration
            states[button] = freshState
            // #17: Core short-click resolution (doubleArmed == false in this branch).
            switch PressGestureExclusion.resolutionAfterShortClick(
                doubleArmed: false,
                hasSingleAction: singleClickAction != nil
            ) {
            case .runSingleAction:
                if let singleClickAction {
                    MainQueue.async { [weak self] in self?.actionRunner.run(singleClickAction) }
                }
            case .replayNativeClick, .runDoubleAction, .waitForSecondClick:
                postNativeClick(button: button, down: state.nativeDownEvent, up: state.nativeUpEvent)
            }
        }
    }

    /// UP cách vị trí DOWN xa hơn `dragActivationDistance` (10pt) → thả sau kéo, không tính click.
    /// Dưới ngưỡng (kể cả rung tay vài px) → vẫn là click (I3/I7).
    private func isDragRelease(_ state: ButtonState, at location: CGPoint) -> Bool {
        guard let downLocation = state.downLocation else { return false }
        // #18: single Core drag gate.
        return PressGestureExclusion.activatesDrag(
            distance: hypot(location.x - downLocation.x, location.y - downLocation.y),
            activationDistance: CGFloat(dragActivationDistance)
        )
    }

    func cancel(button: MouseButton) {
        // Flush UP đang hoãn trước khi reset để không để DOWN mồ côi (I10 / I2).
        if let up = pendingNativeClickUps.removeValue(forKey: button) {
            poster(up)
        }
        states[button]?.pendingLongHold?.cancel()
        states[button]?.pendingSingleClick?.cancel()
        states[button] = ButtonState()
    }

    func cancelAllTimers() {
        for button in Array(states.keys) {
            states[button]?.pendingLongHold?.cancel()
            states[button]?.pendingSingleClick?.cancel()
        }
    }

    func suppressAllActionsForCurrentPress(button: MouseButton) {
        cancel(button: button)
        var state = ButtonState()
        state.longHoldFired = true
        state.isSuppressed = true
        states[button] = state
    }

    private func fireLongHoldIfStillDown(_ button: MouseButton) {
        guard var state = states[button],
              state.isDown,
              !state.longHoldFired,
              !state.isSuppressed,
              let action = activeAction(button: button, trigger: .longHold)
        else {
            return
        }

        state.longHoldFired = true
        state.pendingLongHold = nil
        state.pendingSingleClick?.cancel()
        state.pendingSingleClick = nil
        states[button] = state
        actionRunner.run(action)
    }

    private func shouldIgnoreBouncePress(state: ButtonState, event: CGEvent) -> Bool {
        guard let firstClickUpDate = state.firstClickUpDate,
              let firstClickUpLocation = state.firstClickUpLocation,
              let firstClickPressDuration = state.firstClickPressDuration
        else {
            return false
        }
        // Shared bounce rule (all three isBounceDown sites): only a short previous
        // press can be contact bounce; a legit fast second click after a longer
        // first press must register as double.
        guard maximumBouncePressDuration > 0,
              firstClickPressDuration >= 0,
              firstClickPressDuration <= maximumBouncePressDuration
        else {
            return false
        }
        // #19: single settings-driven Core bounce gate (no hardcoded copy).
        return PressGestureExclusion.isBounceDown(
            sinceLastUp: clock().timeIntervalSince(firstClickUpDate),
            distance: hypot(event.location.x - firstClickUpLocation.x, event.location.y - firstClickUpLocation.y),
            minimumDoubleClickInterval: minimumDoubleClickInterval,
            maximumBounceDistance: settings.timing.maximumBounceDistance
        )
    }

    private func replayNativeSingleClickIfStillPending(_ button: MouseButton) {
        // ScheduledTask đảm bảo closure chỉ chạy sau đúng doubleClickWindow;
        // không cần guard Date() để kiểm tra lại (ManualScheduler có thể fire ngay).
        guard var state = states[button], state.firstClickUpDate != nil else {
            return
        }

        state.pendingSingleClick = nil
        states[button] = ButtonState()
        postNativeClick(button: button, down: state.nativeDownEvent, up: state.nativeUpEvent)
    }

    private func fireSingleClick(button: MouseButton, action: UserAction) {
        // ScheduledTask đảm bảo closure chỉ chạy sau đúng doubleClickWindow;
        // không cần guard Date() để kiểm tra lại (ManualScheduler có thể fire ngay).
        guard var state = states[button], state.firstClickUpDate != nil else {
            return
        }

        state.pendingSingleClick = nil
        states[button] = ButtonState()
        // Settings may have changed between DOWN/UP and this delayed fire:
        // never fire a stale action.
        guard activeAction(button: button, trigger: .singleClick) == action else {
            return
        }
        actionRunner.run(action)
    }

    /// Post native click theo I2: DOWN ngay, UP hoãn `nativeClickUpSplitDelay` (40ms) qua scheduler.
    /// Nếu cancel() được gọi trước khi UP được post, UP được flush ngay để không để DOWN mồ côi.
    private func postNativeClick(button: MouseButton, down: CGEvent?, up: CGEvent?) {
        guard let down, let up else { return }
        // #20: shared preparation via Core plan (I2: DOWN now, UP deferred).
        let plan = PressGestureExclusion.NativeClickReplayPlan()
        guard let prepared = prepareNativeClick(down: down, up: up, plan: plan) else { return }
        // Flush any still-deferred UP for this button before posting the new DOWN:
        // overwriting the slot would orphan the first replay's DOWN.
        if let pendingUp = pendingNativeClickUps.removeValue(forKey: button) {
            poster(pendingUp)
        }
        poster(prepared.down)
        pendingNativeClickUps[button] = prepared.up
        scheduler.schedule(after: plan.postUpDelay) { [weak self] in
            guard let self, let pending = pendingNativeClickUps[button], pending === prepared.up else { return }
            pendingNativeClickUps[button] = nil
            poster(pending)
        }
    }

    func handles(_ button: MouseButton) -> Bool {
        guard let profile = settings.profile(for: button) else {
            return false
        }
        return profile.mappings.contains(where: \.isActive)
    }

    private func hasActiveMapping(for button: MouseButton) -> Bool {
        handles(button)
    }

    /// Double ON = toggle enabled (kể cả khi chưa gán action) → FSM phải vào CLICK_PENDING.
    func isDoubleArmed(button: MouseButton) -> Bool {
        settings.mapping(button: button, trigger: .doubleClick)?.enabled == true
    }

    func activeAction(button: MouseButton, trigger: ButtonTrigger) -> UserAction? {
        let mapping = settings.mapping(button: button, trigger: trigger)
        guard mapping?.isActive == true else {
            return nil
        }
        return mapping?.effectiveAction
    }
}
