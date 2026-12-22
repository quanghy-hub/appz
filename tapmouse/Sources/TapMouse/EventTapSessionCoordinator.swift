import AppKit
import ApplicationServices
import AppzFoundation
import CoreGraphics
import Foundation
import TapMouseCore

/// Quản lý vòng đời phiên nhấn (primary press session) và các timer của nó
/// (t1, longHold, watchdog, t2): state phiên, lọc bounce, xử lý UP/DOWN trong phiên.
/// (Session/timer logic owned here; dependencies via provider closures.)
/// chỉ khác là các dependency được truyền qua provider closure / tham số khởi tạo
/// thay vì truy cập trực tiếp thuộc tính của controller. **Main thread only**
/// (cùng run loop với event tap), như controller sở hữu nó.
final class EventTapSessionCoordinator {
    var activeSessions: [MouseButton: PrimaryPressSession] = [:]
    var lastPrimaryUp: [MouseButton: (date: Date, location: CGPoint, pressDuration: TimeInterval)] = [:]
    var lastPrimaryDownDate: [MouseButton: Date] = [:]
    var bounceIgnoredPresses: Set<MouseButton> = []

    let buttonClickRecognizer: ButtonClickActionRecognizer
    let mappingEngine: MappingEngine
    let actionRunner: ActionRunner

    var sessionSchedulerProvider: () -> Scheduler = { MainQueueScheduler.shared }
    var holdComboSettingsProvider: () -> HoldComboSettings = { .default }
    var maximumBounceDistanceProvider: () -> Double = { 0 }
    var postNativeClickTransactionProvider: (CGEvent, CGEvent) -> Void = { _, _ in }
    var postNativeUpProvider: (CGEvent, MouseButton) -> Void = { _, _ in }

    init(
        buttonClickRecognizer: ButtonClickActionRecognizer,
        mappingEngine: MappingEngine,
        actionRunner: ActionRunner
    ) {
        self.buttonClickRecognizer = buttonClickRecognizer
        self.mappingEngine = mappingEngine
        self.actionRunner = actionRunner
    }

    var holdComboSettings: HoldComboSettings {
        holdComboSettingsProvider()
    }

    var sessionScheduler: Scheduler {
        sessionSchedulerProvider()
    }

    /// Xoá toàn bộ state phiên (gọi từ `resetInputState` của controller,
    /// đúng vị trí cũ).
    func clearAll() {
        activeSessions.removeAll()
        lastPrimaryUp.removeAll()
        lastPrimaryDownDate.removeAll()
        bounceIgnoredPresses.removeAll()
    }

    // MARK: - Session button UP

    func handleSessionButtonUp(
        _ button: MouseButton,
        session: PrimaryPressSession,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if session.didDrag {
            session.cancelAllTimers()
            session.transition(to: .closed)
            activeSessions[button] = nil
            buttonClickRecognizer.cancel(button: button)
            _ = mappingEngine.handle(.buttonUp(button), settings: holdComboSettings)
            if session.dragForwarded {
                return Unmanaged.passUnretained(event)
            }
            return nil
        }

        // #16: single Core press-end gate (I1+I5+I7) — a claimed press never resolves to a click.
        // didDrag case above already returned; here combo/long-hold claims close without replay.
        if !session.didDrag,
           PressGestureExclusion.resolutionAtPressEnd(
               dragForwarded: session.dragForwarded,
               comboConsumed: session.state == .consumedByCombo,
               longHoldFired: session.longHoldFired
           ) == .closeWithoutClick
        {
            closeSession(button)
            return nil
        }

        switch session.state {
        case .pending:
            // B1 UP < t1 → SHORT CLICK
            session.cancelAllTimers()
            _ = mappingEngine.handle(.buttonUp(button), settings: holdComboSettings)
            handleShortClick(button, session: session, event: event)
            return nil

        case .hold:
            // B1 UP in HOLD (I5): Long Hold đã chiếm → close, no replay.
            // Nếu chưa chạy gì (chưa tới longHoldDelay / không bật Long Hold) → coi như 1 click
            // để không mất click khi giữ hơi lâu (CANCEL → replay theo STATE_MACHINE.md).
            switch PressGestureExclusion.resolutionAfterHoldUp(longHoldFired: session.longHoldFired) {
            case .closeWithoutReplay:
                closeSession(button)
            case .normalClick:
                // GA1 fix: thông báo engine rằng primary đã nhả để activePrimaryButton được clear.
                // Nếu bỏ sót dòng này, activePrimaryButton vẫn set → scroll tiếp theo bị
                // treat như hold-combo secondary (consumed/combo) cho dù primary đã nhả.
                _ = mappingEngine.handle(.buttonUp(button), settings: holdComboSettings)
                runSingleResolution(button: button, session: session, fallbackUpEvent: event)
            }
            return nil

        case .consumedByCombo:
            // B1 UP after combo → close, no native replay
            closeSession(button)
            return nil

        case .secondClick:
            // B1 UP during SECOND_CLICK → DOUBLE
            let doubleAction = buttonClickRecognizer.activeAction(button: button, trigger: .doubleClick)
            session.cancelAllTimers()
            if let doubleAction {
                session.transition(to: .closed)
                activeSessions[button] = nil
                buttonClickRecognizer.cancel(button: button)
                _ = mappingEngine.handle(.buttonUp(button), settings: holdComboSettings)
                MainQueue.async { [weak self] in
                    self?.actionRunner.run(doubleAction)
                }
            } else {
                // Double armed nhưng chưa gán action → fallback về SINGLE
                runSingleResolution(button: button, session: session, fallbackUpEvent: event)
            }
            return nil

        case .clickPending, .closed:
            return nil
        }
    }

    // MARK: - Session button DOWN

    func handleSessionButtonDown(
        _: MouseButton,
        session: PrimaryPressSession,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        switch session.state {
        case .clickPending:
            // B1 DOWN < t2 → SECOND_CLICK
            // A3: cập nhật nativeDownEvent với sự kiện nhấn lần hai để
            // replay/drag sau đó dùng đúng vị trí/timestamp của lần nhấn cuối.
            if let downCopy = event.copy() {
                session.nativeDownEvent = downCopy
            }
            // C1: xóa nativeUpEvent (UP lần 1) để runSingleResolution dùng
            // fallbackUpEvent (UP lần 2 thực sự) thay vì UP lần 1 sai vị trí/timestamp.
            session.nativeUpEvent = nil
            session.t2WorkItem?.cancel()
            session.t2WorkItem = nil
            session.transition(to: .secondClick)
            scheduleWatchdog(for: session)
            return nil

        default:
            return nil
        }
    }

    // MARK: - SHORT CLICK → SINGLE / DOUBLE path

    func handleShortClick(
        _ button: MouseButton,
        session: PrimaryPressSession,
        event: CGEvent
    ) {
        session.nativeUpEvent = event.copy()

        if buttonClickRecognizer.isDoubleArmed(button: button) {
            // Double ON → CLICK_PENDING, wait t2
            session.transition(to: .clickPending)
            TapMouseFileLog.shared.write("FSM short \(button.displayName) → clickPending (wait t2)")
            let t2 = buttonClickRecognizer.doubleClickWindow
            let task = sessionScheduler.schedule(after: t2) { [weak self] in
                self?.handleT2Expired(button: button)
            }
            session.t2WorkItem = task
        } else {
            // Double OFF → fire single or replay native click
            TapMouseFileLog.shared.write("FSM short \(button.displayName) → single (double off)")
            runSingleResolution(button: button, session: session, fallbackUpEvent: session.nativeUpEvent)
        }
    }

    func handleT2Expired(button: MouseButton) {
        guard let session = activeSessions[button], session.state == .clickPending else { return }
        session.t2WorkItem = nil
        TapMouseFileLog.shared.write("FSM t2 expired \(button.displayName) → single")
        runSingleResolution(button: button, session: session, fallbackUpEvent: nil)
    }

    /// Kết thúc 1 cú click bằng SINGLE: chạy single action, hoặc replay native click nếu không có action.
    func runSingleResolution(
        button: MouseButton,
        session: PrimaryPressSession,
        fallbackUpEvent: CGEvent?
    ) {
        let singleAction = buttonClickRecognizer.activeAction(button: button, trigger: .singleClick)
        session.cancelAllTimers()
        session.transition(to: .closed)
        activeSessions[button] = nil
        if let singleAction {
            TapMouseFileLog.shared.write("FSM single \(button.displayName) → run action")
            MainQueue.async { [weak self] in
                self?.actionRunner.run(singleAction)
            }
        } else {
            TapMouseFileLog.shared.write("FSM single \(button.displayName) → replay native click")
            postNativeClickTransactionProvider(session.nativeDownEvent, session.nativeUpEvent ?? fallbackUpEvent ?? session.nativeDownEvent)
        }
    }

    // MARK: - t1 (tapActionDelay) timer

    func scheduleT1(for session: PrimaryPressSession) {
        let button = session.button
        let t1 = holdComboSettings.timing.tapActionDelay
        let task = sessionScheduler.schedule(after: t1) { [weak self] in
            self?.handleT1Expired(button: button)
        }
        session.t1WorkItem = task
    }

    func handleT1Expired(button: MouseButton) {
        guard let session = activeSessions[button], session.state == .pending else { return }
        session.t1WorkItem = nil
        // t1 expired without buttonUp -> User is actively holding the button
        session.transition(to: .hold)
        TapMouseFileLog.shared.write("FSM t1 expired \(button.displayName) → hold")
    }

    // MARK: - longHoldDelay (Long Hold trigger) timer

    func scheduleLongHold(for session: PrimaryPressSession) {
        guard buttonClickRecognizer.activeAction(button: session.button, trigger: .longHold) != nil else {
            return
        }
        let button = session.button
        let task = sessionScheduler.schedule(after: buttonClickRecognizer.longHoldDelay) { [weak self] in
            self?.handleLongHoldFired(button: button)
        }
        session.longHoldWorkItem = task
    }

    func handleLongHoldFired(button: MouseButton) {
        guard let session = activeSessions[button],
              !session.longHoldFired,
              session.state == .pending || session.state == .hold,
              let action = buttonClickRecognizer.activeAction(button: button, trigger: .longHold)
        else {
            return
        }
        guard !PressGestureExclusion.blocks(
            incoming: .longHold,
            dragForwarded: session.dragForwarded,
            comboConsumed: session.state == .consumedByCombo,
            longHoldFired: session.longHoldFired
        ) else {
            // Gesture khác đã chiếm cú bấm → longHold không được chiếm
            // (một cú = một kết quả)
            TapMouseFileLog.shared.write("FSM longHold suppressed \(button.displayName) — gesture already claimed (drag=\(session.dragForwarded))")
            return
        }
        session.longHoldWorkItem = nil
        session.longHoldFired = true
        // Long Hold chiếm cú bấm: chuyển vào HOLD để B1 UP không kích hoạt single/double/native
        session.transition(to: .hold)
        TapMouseFileLog.shared.write("FSM longHold fired \(button.displayName) → hold")
        MainQueue.async { [weak self] in
            self?.actionRunner.run(action)
        }
    }

    // MARK: - Bounce / chatter filter (minimumDoubleClickInterval)

    /// Một DOWN được coi là nhiễu khi đến quá nhanh sau UP cuối cùng, ở cùng vị trí (≤ maximumBounceDistance).
    /// Bán kính lấy từ settings (`ButtonActionTiming.maximumBounceDistance`, 0 = tắt filter).
    func shouldSuppressBounceDown(_ button: MouseButton, event: CGEvent) -> Bool {
        guard let last = lastPrimaryUp[button] else { return false }
        // Shared bounce rule (all three isBounceDown sites): only a short
        // previous press (<= maximumBouncePressDuration) can be contact bounce.
        // A legit fast second click after a >60ms first press must register.
        let maxPressDuration = buttonClickRecognizer.maximumBouncePressDuration
        guard maxPressDuration > 0, last.pressDuration >= 0, last.pressDuration <= maxPressDuration else {
            return false
        }
        // #19: single Core bounce gate, settings-driven window/distance.
        return PressGestureExclusion.isBounceDown(
            sinceLastUp: Date().timeIntervalSince(last.date),
            distance: hypot(event.location.x - last.location.x, event.location.y - last.location.y),
            minimumDoubleClickInterval: buttonClickRecognizer.minimumDoubleClickInterval,
            maximumBounceDistance: maximumBounceDistanceProvider()
        )
    }

    // MARK: - Watchdog

    /// Watchdog hẹn lại mỗi 1s và hỏi `watchdogVerdict` (Core) thay vì tự quyết:
    /// - non-forwarded: quá timeout theo tổng thời gian giữ → clear suppressing (no native UP).
    /// - forwarded drag: đo thời gian im lặng; chưa quá hạn thì tiếp tục hẹn lại,
    ///   quá hạn (UP thất lạc, vd. BT disconnect) → `clearStalePrimary` bắt buộc post native UP.
    ///
    /// I9: khi `dragForwarded == true` ngưng di chuyển không phải là UP trong timeout;
    /// chỉ im lặng vượt timeout mới coi là UP bị mất.
    func scheduleWatchdog(for session: PrimaryPressSession) {
        session.watchdogWorkItem?.cancel()
        let button = session.button
        let task = sessionScheduler.schedule(after: 1.0) { [weak self, weak session] in
            guard let self, let session, session.state != .closed else { return }
            let now = Date()
            let silence = now.timeIntervalSince(max(session.lastActivity, session.createdAt))
            let heldDuration = now.timeIntervalSince(session.createdAt)
            // Single Core watchdog verdict (I9): forwarded drags measure silence,
            // non-forwarded presses measure total held duration.
            switch PressGestureExclusion.watchdogVerdict(
                dragForwarded: session.dragForwarded,
                silence: silence,
                heldDuration: heldDuration
            ) {
            case .keepWaiting, .forwardDragContinuation:
                // Not stale yet (or drag still active): reschedule. Previously the
                // forwarded-drag branch nilled the work item and never rescheduled,
                // so a lost UP mid-drag left session+ledger stuck forever.
                self.scheduleWatchdog(for: session)
            case .clearWithoutNativeUp:
                self.clearStalePrimarySuppressingActions(button)
            case .clearAndPostNativeUp:
                self.clearStalePrimary(button)
            }
        }
        session.watchdogWorkItem = task
    }

    /// Watchdog clear for a still-held non-forwarded press: suppress the recognizer
    /// instead of cancel + engine UP, and leave the engine primary intact so a
    /// hold-combo survives past the 4s watchdog. The later real UP is then matched
    /// against the suppressed recognizer state (no phantom single/delayed-single)
    /// and clears the engine primary through the normal UP path; if that UP never
    /// arrives, the engine's stale-state timeout reclaims it.
    func clearStalePrimarySuppressingActions(_ button: MouseButton) {
        guard let session = activeSessions.removeValue(forKey: button) else { return }
        TapMouseFileLog.shared
            .write("EventTapController: clearing stale held primary \(button.displayName) (suppressing recognizer, keeping hold-combo primary)")
        session.cancelAllTimers()
        session.transition(to: .closed)
        buttonClickRecognizer.suppressAllActionsForCurrentPress(button: button)
    }

    func clearStalePrimary(_ button: MouseButton) {
        TapMouseFileLog.shared.write("EventTapController: clearing stale primary button \(button.displayName) (physical button is up or timed out)")
        if let session = activeSessions.removeValue(forKey: button) {
            session.cancelAllTimers()
            session.transition(to: .closed)
            buttonClickRecognizer.cancel(button: button)
            if session.dragForwarded {
                postNativeUpProvider(session.nativeDownEvent, button)
            }
            // Nhánh "cú bấm ngắn trong watchdog" đã loại bỏ: watchdog chỉ kích hoạt
            // sau elapsed > 4s nên timeIntervalSince(createdAt) < 1.0 không bao giờ
            // đúng; ngoài ra nhánh cũ truyền cùng object làm cả down lẫn up (bug I8).
        }
        _ = mappingEngine.handle(.buttonUp(button), settings: holdComboSettings)
    }

    // MARK: - Session lifecycle

    func closeSession(_ button: MouseButton) {
        guard let session = activeSessions.removeValue(forKey: button) else { return }
        session.cancelAllTimers()
        session.transition(to: .closed)
        buttonClickRecognizer.cancel(button: button)
        if session.dragForwarded {
            postNativeUpProvider(session.nativeDownEvent, button)
        }
        _ = mappingEngine.handle(.buttonUp(button), settings: holdComboSettings)
    }
}
