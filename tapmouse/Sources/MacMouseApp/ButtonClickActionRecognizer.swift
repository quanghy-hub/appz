import ApplicationServices
import Foundation
import MacMouseCore

final class ButtonClickActionRecognizer {
    private struct ButtonState {
        var isDown = false
        var downDate = Date()
        var downLocation: CGPoint?
        var firstClickUpDate: Date?
        var firstClickUpLocation: CGPoint?
        var longHoldFired = false
        var isSuppressed = false
        var isIgnoringBouncePress = false
        var pendingLongHold: DispatchWorkItem?
        var pendingSingleClick: DispatchWorkItem?
        var nativeDownEvent: CGEvent?
        var nativeUpEvent: CGEvent?
        var defersLongHoldForCombo = false
    }

    private var settings: ButtonActionSettings
    private let actionRunner: ActionRunner
    private var states: [MouseButton: ButtonState] = [:]
    var doubleClickWindow: TimeInterval {
        settings.timing.doubleClickWindow
    }

    var minimumDoubleClickInterval: TimeInterval {
        settings.timing.minimumDoubleClickInterval
    }

    var longHoldDelay: TimeInterval {
        settings.timing.longHoldDelay
    }

    private let maximumBounceDistance: CGFloat = .init(TapMouseConstants.maximumBounceDistance)

    init(settings: ButtonActionSettings, actionRunner: ActionRunner) {
        self.settings = settings
        self.actionRunner = actionRunner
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

        if state.firstClickUpDate != nil {
            state.pendingSingleClick?.cancel()
            state.pendingSingleClick = nil
        }

        state.isDown = true
        state.downDate = Date()
        state.downLocation = event.location
        state.longHoldFired = false
        state.isSuppressed = false
        state.isIgnoringBouncePress = false
        state.nativeDownEvent = event.copy()
        state.nativeUpEvent = nil
        state.defersLongHoldForCombo = defersLongHoldForCombo

        if activeAction(button: button, trigger: .longHold) != nil {
            let workItem = DispatchWorkItem { [weak self] in
                self?.fireLongHoldIfStillDown(button)
            }
            state.pendingLongHold?.cancel()
            state.pendingLongHold = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + longHoldDelay, execute: workItem)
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

        let now = Date()
        let doubleClickAction = activeAction(button: button, trigger: .doubleClick)
        let singleClickAction = activeAction(button: button, trigger: .singleClick)

        let isDrag: Bool
        if let downLoc = state.downLocation {
            let dist = hypot(event.location.x - downLoc.x, event.location.y - downLoc.y)
            isDrag = dist > maximumBounceDistance
        } else {
            isDrag = false
        }

        if !isDrag,
           let firstClickUpDate = state.firstClickUpDate,
           now.timeIntervalSince(firstClickUpDate) <= doubleClickWindow
        {
            state.pendingSingleClick?.cancel()
            states[button] = ButtonState()
            if let doubleClickAction {
                DispatchQueue.main.async { [weak self] in
                    self?.actionRunner.run(doubleClickAction)
                }
            }
            return true
        }

        state.firstClickUpDate = isDrag ? nil : now
        state.firstClickUpLocation = isDrag ? nil : event.location
        if !isDrag, doubleClickAction != nil {
            if let singleClickAction {
                let workItem = DispatchWorkItem { [weak self] in
                    self?.fireSingleClick(button: button, action: singleClickAction)
                }
                state.pendingSingleClick?.cancel()
                state.pendingSingleClick = workItem
                states[button] = state
                DispatchQueue.main.asyncAfter(deadline: .now() + doubleClickWindow, execute: workItem)
            } else {
                let workItem = DispatchWorkItem { [weak self] in
                    self?.replayNativeSingleClickIfStillPending(button)
                }
                state.pendingSingleClick?.cancel()
                state.pendingSingleClick = workItem
                states[button] = state
                DispatchQueue.main.asyncAfter(deadline: .now() + doubleClickWindow, execute: workItem)
            }
        } else {
            states[button] = ButtonState()
            if let singleClickAction {
                DispatchQueue.main.async { [weak self] in
                    self?.actionRunner.run(singleClickAction)
                }
            } else {
                postNativeClick(down: state.nativeDownEvent, up: state.nativeUpEvent)
            }
        }

        return true
    }

    func cancel(button: MouseButton) {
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
              Date().timeIntervalSince(firstClickUpDate) < minimumDoubleClickInterval,
              let firstClickUpLocation = state.firstClickUpLocation
        else {
            return false
        }

        let distance = hypot(
            event.location.x - firstClickUpLocation.x,
            event.location.y - firstClickUpLocation.y
        )
        return distance <= maximumBounceDistance
    }

    private func replayNativeSingleClickIfStillPending(_ button: MouseButton) {
        guard var state = states[button],
              let firstClickUpDate = state.firstClickUpDate,
              Date().timeIntervalSince(firstClickUpDate) >= doubleClickWindow
        else {
            return
        }

        state.pendingSingleClick = nil
        states[button] = ButtonState()
        postNativeClick(down: state.nativeDownEvent, up: state.nativeUpEvent)
    }

    private func fireSingleClick(button: MouseButton, action: UserAction) {
        guard var state = states[button],
              let firstClickUpDate = state.firstClickUpDate,
              Date().timeIntervalSince(firstClickUpDate) >= doubleClickWindow
        else {
            return
        }

        state.pendingSingleClick = nil
        states[button] = ButtonState()
        actionRunner.run(action)
    }

    private func postNativeClick(down: CGEvent?, up: CGEvent?) {
        guard let down, let up else {
            return
        }

        down.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)
        up.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)

        let upLocation = up.location
        down.location = upLocation
        up.location = upLocation

        let downTime = down.timestamp
        if up.timestamp <= downTime {
            up.timestamp = downTime + 10_000_000 // 10ms in nanoseconds
        }

        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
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
