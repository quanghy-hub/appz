import AppKit
import ApplicationServices
import AppzFoundation
import CoreGraphics
import Foundation
import TapMouseCore

/// Quản lý vòng đời phiên nhấn (primary press session) và các timer của nó
/// (t1, longHold, watchdog, t2): state phiên, lọc bounce, xử lý UP/DOWN trong phiên.
/// Tách ra từ `EventTapController+SessionHandling` + `+Timers`; logic giữ nguyên 1-1,
/// chỉ khác là các dependency được truyền qua provider closure / tham số khởi tạo
/// thay vì truy cập trực tiếp thuộc tính của controller. **Main thread only**
/// (cùng run loop với event tap), như controller sở hữu nó.
final class EventTapSessionCoordinator {
    var activeSessions: [MouseButton: PrimaryPressSession] = [:]
    var lastPrimaryUp: [MouseButton: (date: Date, location: CGPoint)] = [:]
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
        let window = buttonClickRecognizer.minimumDoubleClickInterval
        let maximumDistance = maximumBounceDistanceProvider()
        guard window > 0,
              maximumDistance > 0,
              let last = lastPrimaryUp[button],
              Date().timeIntervalSince(last.date) < window
        else {
            return false
        }
        let distance = hypot(event.location.x - last.location.x, event.location.y - last.location.y)
        return distance <= maximumDistance
    }

    // MARK: - Watchdog

    /// Watchdog chỉ dọn session **không** đang forward drag (chưa post native down): xoá session +
    /// reset MappingEngine, không post UP mồ côi.
    ///
    /// I9: khi `dragForwarded == true` (app/menu đang giữ nút) thì không có chuyện "im lặng > 4s
    /// là đã nhả" — ngưng di chuyển không phải là UP. Synthesize UP từ inactivity sẽ cắt drag
    /// giữa lúc người dùng đang kéo/giữ chuột. Trường hợp tap bị macOS tắt (mất event UP) được
    /// hồi phục ở nhánh `tapDisabledByTimeout` (`resetInputState`), không phải ở watchdog.
    func scheduleWatchdog(for session: PrimaryPressSession) {
        session.watchdogWorkItem?.cancel()
        let button = session.button
        let task = sessionScheduler.schedule(after: 1.0) { [weak self, weak session] in
            guard let self, let session, session.state != .closed else { return }
            if session.dragForwarded {
                // I9: drag đang mở native session → không bao giờ synthesize UP từ inactivity.
                session.watchdogWorkItem = nil
                return
            }
            let elapsed = Date().timeIntervalSince(session.createdAt)
            if elapsed > TapMouseConstants.primaryHoldWatchdogTimeout {
                self.clearStalePrimary(button)
                return
            }
            self.scheduleWatchdog(for: session)
        }
        session.watchdogWorkItem = task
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
