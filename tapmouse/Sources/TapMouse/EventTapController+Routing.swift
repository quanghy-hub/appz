import ApplicationServices
import AppzFoundation
import Foundation
import TapMouseCore

extension EventTapController {
    // MARK: - MappingEngine decision routing

    func processDelayedButtonUp(
        _ button: MouseButton,
        event: CGEvent,
        mappingDecision: MappingDecision
    ) -> Unmanaged<CGEvent>? {
        processDecision(
            .buttonUp(button),
            event: event,
            decision: mappingDecision,
            activePrimaryBeforeDecision: nil
        )
    }

    func processDecision(
        _ mappingEvent: MappingEvent,
        event: CGEvent,
        decision: MappingDecision,
        activePrimaryBeforeDecision: MouseButton?
    ) -> Unmanaged<CGEvent>? {
        if decision.consumesButtonAction || decision.shouldBlockOriginalInput {
            return processComboDecision(
                mappingEvent,
                event: event,
                decision: decision,
                activePrimaryBeforeDecision: activePrimaryBeforeDecision
            )
        }
        return routeButtonEvent(mappingEvent, event: event)
    }

    /// Combo đã khớp (chiếm action của nút hoặc chặn input gốc).
    private func processComboDecision(
        _ mappingEvent: MappingEvent,
        event: CGEvent,
        decision: MappingDecision,
        activePrimaryBeforeDecision: MouseButton?
    ) -> Unmanaged<CGEvent>? {
        let primary = activePrimaryBeforeDecision ?? mappingEngine.activePrimaryButton
        if let primary, let session = sessionCoordinator.activeSessions[primary] {
            if PressGestureExclusion.blocks(
                incoming: .combo,
                dragForwarded: session.dragForwarded,
                comboConsumed: session.state == .consumedByCombo,
                longHoldFired: session.longHoldFired
            ) {
                // Một cơ chế khác đã chiếm cú bấm → KHÔNG chạy combo,
                // event chạy native (vd. cuộn menu đang mở). Một cú = một kết quả.
                TapMouseFileLog.shared
                    .write("FSM combo suppressed — gesture already claimed (drag=\(session.dragForwarded) longHold=\(session.longHoldFired))")
                return Unmanaged.passUnretained(event)
            }
            session.cancelAllTimers()
            session.transition(to: .consumedByCombo)
            buttonClickRecognizer.suppressAllActionsForCurrentPress(button: primary)
        }

        if case let .executeAction(action, _) = decision {
            buttonClickRecognizer.cancelAllTimers()
            MainQueue.async { [weak self] in
                self?.actionRunner.run(action)
            }
            if action.alwaysBlocksOriginalScrollInput {
                return nil
            }
        }

        switch mappingEvent {
        case let .buttonDown(button), let .buttonUp(button):
            if sessionCoordinator.activeSessions[button] == nil {
                buttonClickRecognizer.suppressAllActionsForCurrentPress(button: button)
                // Để lại dấu vết: DOWN/UP nút phụ bị combo nuốt (kèm dragged
                // cũng bị nuốt ở nhánh dragged). Không log sẽ không bao giờ
                // thấy được cú bấm này khi soi dính drag.
                TapMouseFileLog.shared.write("FSM combo consumed \(button.displayName) (\(mappingEvent)) — swallowed")
            }
        default: break
        }

        return decision.shouldBlockOriginalInput ? nil : Unmanaged.passUnretained(event)
    }

    /// Không có combo: DOWN/UP đi vào session của nút primary hoặc bộ nhận diện click.
    private func routeButtonEvent(_ mappingEvent: MappingEvent, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch mappingEvent {
        case let .buttonDown(button):
            let isHoldComboPrimary = holdComboSettings.layer(for: button)?.enabled == true && button.canBeHoldComboPrimary

            if isHoldComboPrimary {
                guard let downCopy = event.copy() else {
                    tapMouseLog("EventTapController: failed to copy down event")
                    return Unmanaged.passUnretained(event)
                }
                let session = PrimaryPressSession(button: button, downEvent: downCopy)
                sessionCoordinator.activeSessions[button] = session
                _ = mappingEngine.handle(.buttonDown(button), settings: holdComboSettings)
                sessionCoordinator.scheduleT1(for: session)
                sessionCoordinator.scheduleLongHold(for: session)
                sessionCoordinator.scheduleWatchdog(for: session)
                if tapMouseIsVerboseLogging { TapMouseFileLog.shared.write("FSM DOWN \(button.displayName) new session (blocked)") }
                return nil
            } else {
                let recognized = buttonClickRecognizer.buttonDown(button, event: event, defersLongHoldForCombo: false)
                if tapMouseIsVerboseLogging { TapMouseFileLog.shared.write("FSM DOWN \(button.displayName) no-session path pass=\(!recognized)") }
                return recognized ? nil : Unmanaged.passUnretained(event)
            }

        case let .buttonUp(button):
            // UP của cú DOWN vừa bị bỏ qua vì nhiễu → nuốt luôn, không chạy action nào
            if sessionCoordinator.bounceIgnoredPresses.remove(button) != nil {
                if tapMouseIsVerboseLogging { TapMouseFileLog.shared.write("FSM UP \(button.displayName) swallowed (bounce pair)") }
                return nil
            }
            if let session = sessionCoordinator.activeSessions[button] {
                return sessionCoordinator.handleSessionButtonUp(button, session: session, event: event)
            } else {
                let handled = buttonClickRecognizer.buttonUp(button, event: event)
                if tapMouseIsVerboseLogging { TapMouseFileLog.shared.write("FSM UP \(button.displayName) no-session handled=\(handled)") }
                return handled ? nil : Unmanaged.passUnretained(event)
            }

        case .scroll:
            return Unmanaged.passUnretained(event)
        }
    }

    // MARK: - Reset & delegating passthroughs (owned types)

    func resetInputState() {
        // I10/I12: UP đang bị normalizer giữ lại phải được giao **trước** khi xoá state.
        // `pendingReleaseEvents.removeAll()` không giao UP sẽ biến DOWN đã tới app thành DOWN mồ côi
        // (drag dính, chỉ Esc hủy).
        eventInputNormalizer.flushPendingReleases()
        eventInputNormalizer.flushPendingReplayUps()
        eventInputNormalizer.releaseSuppressedButtons()
        for button in MouseButton.allCases {
            eventInputNormalizer.cancelPendingRelease(for: button)
            buttonClickRecognizer.cancel(button: button)
        }
        for session in sessionCoordinator.activeSessions.values {
            session.cancelAllTimers()
            session.transition(to: .closed)
        }
        eventInputNormalizer.clearPendingReleases()
        sessionCoordinator.clearAll()
        eventInputNormalizer.normalizer.reset()
        mappingEngine.reset()
        pressLedger.reset()
    }
}
