import AppKit
import CoreGraphics
import Foundation
import TapMouseCore

// MARK: - Session Button Event Handling

extension EventTapController {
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
            postNativeClickTransaction(
                down: session.nativeDownEvent,
                up: session.nativeUpEvent ?? fallbackUpEvent ?? session.nativeDownEvent
            )
        }
    }
}
