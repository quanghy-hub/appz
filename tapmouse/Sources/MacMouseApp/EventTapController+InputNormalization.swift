import ApplicationServices
import Darwin
import Foundation
import MacMouseCore

extension EventTapController {
    private static let eventTimestampScale: TimeInterval = {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
    }()

    func normalizesInput(_ mappingEvent: MappingEvent, event: CGEvent) -> Bool {
        let button: MouseButton
        switch mappingEvent {
        case let .buttonDown(mappedButton), let .buttonUp(mappedButton):
            button = mappedButton
        case .scroll:
            return false
        }

        guard shouldNormalize(button),
              let sample = mouseInputSample(mappingEvent, event: event)
        else {
            return false
        }

        switch inputNormalizer.handle(sample) {
        case .deliver:
            return false
        case let .delayRelease(button, gracePeriod):
            guard let pendingEvent = event.copy() else {
                return false
            }
            schedulePendingRelease(button, event: pendingEvent, gracePeriod: gracePeriod)
            return true
        case .deliverThenDeliver:
            cancelPendingRelease(for: button)
            let decision = pendingReleaseDecisions.removeValue(forKey: button) ?? .passThrough
            pendingReleaseWasActivePrimary.remove(button)
            deliverPendingRelease(
                button,
                event: pendingReleaseEvents.removeValue(forKey: button),
                mappingDecision: decision
            )
            return false
        case .suppress:
            cancelPendingRelease(for: button)
            pendingReleaseEvents[button] = nil
            return true
        }
    }

    func flushPendingReleases() {
        for button in Array(pendingReleaseEvents.keys) {
            flushPendingRelease(for: button)
        }
    }

    func resetInputState() {
        for button in MouseButton.allCases {
            cancelPendingRelease(for: button)
            buttonClickRecognizer.cancel(button: button)
        }
        for session in activeSessions.values {
            session.cancelAllTimers()
            session.transition(to: .closed)
        }
        pendingReleaseEvents.removeAll()
        pendingReleaseWorkItems.removeAll()
        pendingReleaseDecisions.removeAll()
        pendingReleaseWasActivePrimary.removeAll()
        activeSessions.removeAll()
        lastPrimaryUp.removeAll()
        bounceIgnoredPresses.removeAll()
        inputNormalizer.reset()
        mappingEngine.reset()
    }

    private func schedulePendingRelease(_ button: MouseButton, event: CGEvent, gracePeriod: TimeInterval) {
        cancelPendingRelease(for: button)
        pendingReleaseEvents[button] = event
        let workItem = DispatchWorkItem { [weak self] in
            self?.flushPendingRelease(for: button)
        }
        pendingReleaseWorkItems[button] = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + gracePeriod, execute: workItem)
    }

    private func flushPendingRelease(for button: MouseButton) {
        guard inputNormalizer.releasePending(for: button) != nil else {
            return
        }
        pendingReleaseWorkItems[button] = nil
        let decision = processLogicalButtonUp(button)
        pendingReleaseWasActivePrimary.remove(button)
        deliverPendingRelease(button, event: pendingReleaseEvents.removeValue(forKey: button), mappingDecision: decision)
    }

    private func deliverPendingRelease(
        _ button: MouseButton,
        event: CGEvent?,
        mappingDecision: MappingDecision = .passThrough
    ) {
        guard let event else {
            return
        }
        guard processDelayedButtonUp(button, event: event, mappingDecision: mappingDecision) == nil else {
            event.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)
            event.post(tap: .cgSessionEventTap)
            return
        }
    }

    private func cancelPendingRelease(for button: MouseButton) {
        pendingReleaseWorkItems.removeValue(forKey: button)?.cancel()
    }

    private func mouseInputSample(_ mappingEvent: MappingEvent, event: CGEvent) -> MouseInputSample? {
        let phase: MouseInputPhase
        let button: MouseButton
        switch mappingEvent {
        case let .buttonDown(mappedButton):
            phase = .down
            button = mappedButton
        case let .buttonUp(mappedButton):
            phase = .up
            button = mappedButton
        case .scroll:
            return nil
        }

        return MouseInputSample(
            button: button,
            phase: phase,
            timestamp: Double(event.timestamp) * Self.eventTimestampScale,
            location: MouseInputLocation(x: event.location.x, y: event.location.y)
        )
    }
}
