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
        let maximumDistance = inputNormalizer.configuration.maximumBounceDistance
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
                postNativeUp(session.nativeDownEvent, button: button)
            }
            // Nhánh "cú bấm ngắn trong watchdog" đã loại bỏ: watchdog chỉ kích hoạt
            // sau elapsed > 4s nên timeIntervalSince(createdAt) < 1.0 không bao giờ
            // đúng; ngoài ra nhánh cũ truyền cùng object làm cả down lẫn up (bug I8).
        }
        _ = mappingEngine.handle(.buttonUp(button), settings: holdComboSettings)
    }
}
