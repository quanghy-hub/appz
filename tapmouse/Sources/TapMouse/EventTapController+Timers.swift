import AppKit
import CoreGraphics
import Foundation
import TapMouseCore

// MARK: - Timers, Watchdog & Bounce Filter

extension EventTapController {
    // MARK: - t1 (tapActionDelay) timer

    func scheduleT1(for session: PrimaryPressSession) {
        let button = session.button
        let t1 = holdComboSettings.timing.tapActionDelay
        let workItem = DispatchWorkItem { [weak self] in
            self?.handleT1Expired(button: button)
        }
        session.t1WorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + t1, execute: workItem)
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
        let workItem = DispatchWorkItem { [weak self] in
            self?.handleLongHoldFired(button: button)
        }
        session.longHoldWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + buttonClickRecognizer.longHoldDelay, execute: workItem)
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
        DispatchQueue.main.async { [weak self] in
            self?.actionRunner.run(action)
        }
    }

    // MARK: - Bounce / chatter filter (minimumDoubleClickInterval)

    /// Một DOWN được coi là nhiễu khi đến quá nhanh sau UP cuối cùng, ở cùng vị trí (≤ maximumBounceDistance).
    func shouldSuppressBounceDown(_ button: MouseButton, event: CGEvent) -> Bool {
        let window = buttonClickRecognizer.minimumDoubleClickInterval
        guard window > 0,
              let last = lastPrimaryUp[button],
              Date().timeIntervalSince(last.date) < window
        else {
            return false
        }
        let distance = hypot(event.location.x - last.location.x, event.location.y - last.location.y)
        return distance <= TapMouseConstants.maximumBounceDistance
    }

    // MARK: - Watchdog

    func scheduleWatchdog(for session: PrimaryPressSession) {
        session.watchdogWorkItem?.cancel()
        let button = session.button
        let workItem = DispatchWorkItem { [weak self, weak session] in
            guard let self, let session, session.state != .closed else { return }
            let elapsed = session.dragForwarded
                ? Date().timeIntervalSince(session.lastActivity)
                : Date().timeIntervalSince(session.createdAt)
            if elapsed > TapMouseConstants.primaryHoldWatchdogTimeout {
                self.clearStalePrimary(button)
                return
            }
            self.scheduleWatchdog(for: session)
        }
        session.watchdogWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: workItem)
    }

    func clearStalePrimary(_ button: MouseButton) {
        TapMouseFileLog.shared.write("EventTapController: clearing stale primary button \(button.displayName) (physical button is up or timed out)")
        if let session = activeSessions.removeValue(forKey: button) {
            session.cancelAllTimers()
            let wasConsumed = session.state == .consumedByCombo
            session.transition(to: .closed)
            buttonClickRecognizer.cancel(button: button)
            if session.dragForwarded {
                postNativeUp(session.nativeDownEvent, button: button)
            } else if !wasConsumed, !session.didDrag, Date().timeIntervalSince(session.createdAt) < 1.0 {
                postNativeClickTransaction(down: session.nativeDownEvent, up: session.nativeDownEvent)
            }
        }
        _ = mappingEngine.handle(.buttonUp(button), settings: holdComboSettings)
    }
}
