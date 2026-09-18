import AppKit
import ApplicationServices
import Foundation
import MacMouseCore

let tapMouseGeneratedEventTag = TapMouseConstants.eventSourceTag

enum PrimaryPressSessionState: Equatable {
    case pending
    case waitingForBounce
    case consumedByCombo
    case closed
}

final class PrimaryPressSession {
    let button: MouseButton
    let nativeDownEvent: CGEvent
    let createdAt = Date()
    var bounceWorkItem: DispatchWorkItem?
    var watchdogWorkItem: DispatchWorkItem?
    var didDrag = false
    var dragForwarded = false
    private(set) var state: PrimaryPressSessionState = .pending

    init(button: MouseButton, downEvent: CGEvent) {
        self.button = button
        nativeDownEvent = downEvent
    }

    func transition(to newState: PrimaryPressSessionState) {
        guard state != .closed else { return }
        state = newState
    }
}

final class EventTapController {
    var holdComboSettings: HoldComboSettings
    private var mouseScrollSettings: MouseScrollSettings
    var buttonClickRecognizer: ButtonClickActionRecognizer
    let mappingEngine: MappingEngine
    private let actionRunner: ActionRunner
    var activeSessions: [MouseButton: PrimaryPressSession] = [:]
    var inputNormalizer = MouseInputNormalizer()
    var pendingReleaseEvents: [MouseButton: CGEvent] = [:]
    var pendingReleaseWorkItems: [MouseButton: DispatchWorkItem] = [:]
    var pendingReleaseDecisions: [MouseButton: MappingDecision] = [:]
    var pendingReleaseWasActivePrimary: Set<MouseButton> = []
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var workspaceObservers: [NSObjectProtocol] = []

    init(
        holdComboSettings: HoldComboSettings,
        buttonActionSettings: ButtonActionSettings,
        mouseScrollSettings: MouseScrollSettings,
        mappingEngine: MappingEngine,
        actionRunner: ActionRunner
    ) {
        self.holdComboSettings = holdComboSettings
        self.mouseScrollSettings = mouseScrollSettings
        buttonClickRecognizer = ButtonClickActionRecognizer(
            settings: buttonActionSettings,
            actionRunner: actionRunner
        )
        self.mappingEngine = mappingEngine
        self.actionRunner = actionRunner
    }

    deinit {
        stop()
    }

    func updateSettings(
        holdCombo: HoldComboSettings,
        buttonActions: ButtonActionSettings,
        mouseScroll: MouseScrollSettings
    ) {
        flushPendingReleases()
        holdComboSettings = holdCombo
        mouseScrollSettings = mouseScroll
        buttonClickRecognizer.updateSettings(buttonActions)
    }

    func start() {
        guard eventTap == nil else {
            return
        }

        let events = [
            CGEventType.leftMouseDown,
            CGEventType.leftMouseUp,
            CGEventType.leftMouseDragged,
            CGEventType.rightMouseDown,
            CGEventType.rightMouseUp,
            CGEventType.rightMouseDragged,
            CGEventType.otherMouseDown,
            CGEventType.otherMouseUp,
            CGEventType.otherMouseDragged,
            CGEventType.scrollWheel
        ]

        let eventMask = events.reduce(CGEventMask(0)) { mask, type in
            mask | (1 << CGEventMask(type.rawValue))
        }

        let userInfo = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: eventTapCallback,
            userInfo: userInfo
        ) else {
            fputs("[TapMouse] EventTapController: CGEvent.tapCreate failed - check Accessibility permission\n", stderr)
            TapMouseFileLog.shared.write("EventTapController: CGEvent.tapCreate failed")
            return
        }

        eventTap = tap
        if let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) {
            runLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        setupWorkspaceObservers()
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        removeWorkspaceObservers()
        releaseSuppressedButtons()
        flushPendingReleases()
        resetInputState()
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        runLoopSource = nil
        eventTap = nil
    }

    private func releaseSuppressedButtons() {
        for session in activeSessions.values {
            guard let upEvent = session.nativeDownEvent.copy() else {
                continue
            }

            switch session.button {
            case .left:
                upEvent.type = .leftMouseUp
            case .right:
                upEvent.type = .rightMouseUp
            case .middle, .button3, .button4:
                upEvent.type = .otherMouseUp
                upEvent.setIntegerValueField(
                    .mouseEventButtonNumber,
                    value: Int64(session.button.rawValue)
                )
            }
            upEvent.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)
            upEvent.post(tap: .cgSessionEventTap)
        }
    }

    private func setupWorkspaceObservers() {
        removeWorkspaceObservers()
        let center = NSWorkspace.shared.notificationCenter
        let notifications: [NSNotification.Name] = [
            NSWorkspace.sessionDidResignActiveNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
            NSWorkspace.willSleepNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.screensDidWakeNotification
        ]
        for name in notifications {
            let obs = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.resetInputState()
            }
            workspaceObservers.append(obs)
        }
    }

    private func removeWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            center.removeObserver(obs)
        }
        workspaceObservers.removeAll()
    }

    fileprivate func handle(proxy _: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            resetInputState()
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        if event.getIntegerValueField(.eventSourceUserData) == tapMouseGeneratedEventTag {
            return Unmanaged.passUnretained(event)
        }

        guard AXIsProcessTrusted() else {
            resetInputState()
            return Unmanaged.passUnretained(event)
        }

        if type == .leftMouseDragged || type == .rightMouseDragged || type == .otherMouseDragged {
            let button: MouseButton
            switch type {
            case .leftMouseDragged:
                button = .left
            case .rightMouseDragged:
                button = .right
            default:
                let buttonNumber = event.getIntegerValueField(.mouseEventButtonNumber)
                button = MouseButton(rawValue: Int(buttonNumber)) ?? .middle
            }
            activeSessions[button]?.didDrag = true
            if let session = activeSessions[button] {
                guard session.state != .consumedByCombo else {
                    return nil
                }
                if !session.dragForwarded {
                    session.dragForwarded = true
                    postNativeDown(session.nativeDownEvent)
                }
                return Unmanaged.passUnretained(event)
            }
            if mappingEngine.activePrimaryButton == button || activeSessions[button] != nil {
                return nil
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .scrollWheel {
            if event.isDiscreteMouseWheelScroll {
                if mouseScrollSettings.invertWheelDirection {
                    event.reverseMouseWheelVerticalDirection()
                }
                event.applyVerticalScrollSettings(mouseScrollSettings)
            }
        }

        guard let mappingEvent = MappingEvent(cgEventType: type, event: event) else {
            return Unmanaged.passUnretained(event)
        }

        if normalizesInput(mappingEvent, event: event) {
            return nil
        }

        return process(mappingEvent, event: event)
    }

    func process(_ mappingEvent: MappingEvent, event: CGEvent) -> Unmanaged<CGEvent>? {
        if case let .buttonUp(button) = mappingEvent, let session = activeSessions[button] {
            if session.didDrag {
                session.bounceWorkItem?.cancel()
                session.watchdogWorkItem?.cancel()
                session.transition(to: .closed)
                activeSessions[button] = nil
                _ = mappingEngine.handle(.buttonUp(button), settings: holdComboSettings)
                buttonClickRecognizer.cancel(button: button)
                // If we already forwarded a synthetic mouseDown for the drag, we MUST
                // also let the mouseUp through so WindowServer can close the drag
                // session — regardless of whether the button was consumed by a combo.
                if session.dragForwarded {
                    return Unmanaged.passUnretained(event)
                }
                return nil
            }
            if session.state == .pending {
                session.transition(to: .waitingForBounce)
                guard let upEvent = event.copy() else {
                    fputs("[TapMouse] EventTapController: failed to copy up event\n", stderr)
                    return process(mappingEvent, event: event, mappingDecision: mappingEngine.handle(mappingEvent, settings: holdComboSettings), activePrimaryBeforeDecision: mappingEngine.activePrimaryButton)
                }
                let workItem = DispatchWorkItem { [weak self] in
                    self?.flushBounceRelease(button: button, event: upEvent)
                }
                session.bounceWorkItem = workItem
                DispatchQueue.main.asyncAfter(deadline: .now() + TapMouseConstants.bounceGracePeriod, execute: workItem)
                return nil
            }
        }

        if case let .buttonDown(button) = mappingEvent {
            if let existingSession = activeSessions[button], existingSession.bounceWorkItem != nil {
                existingSession.bounceWorkItem?.cancel()
                existingSession.bounceWorkItem = nil
                if existingSession.state == .waitingForBounce {
                    existingSession.transition(to: .pending)
                }
                return nil
            }
        }

        let activePrimaryBeforeDecision = mappingEngine.activePrimaryButton
        let decision = mappingEngine.handle(mappingEvent, settings: holdComboSettings)
        return process(mappingEvent, event: event, mappingDecision: decision, activePrimaryBeforeDecision: activePrimaryBeforeDecision)
    }

    private func flushBounceRelease(button: MouseButton, event: CGEvent) {
        guard let session = activeSessions[button] else { return }
        session.bounceWorkItem = nil
        let decision = mappingEngine.handle(.buttonUp(button), settings: holdComboSettings)
        _ = process(.buttonUp(button), event: event, mappingDecision: decision, activePrimaryBeforeDecision: button)
    }

    func processDelayedButtonUp(
        _ button: MouseButton,
        event: CGEvent,
        mappingDecision: MappingDecision
    ) -> Unmanaged<CGEvent>? {
        process(
            .buttonUp(button),
            event: event,
            mappingDecision: mappingDecision,
            activePrimaryBeforeDecision: nil
        )
    }

    func processLogicalButtonUp(_ button: MouseButton) -> MappingDecision {
        let wasActivePrimary = mappingEngine.isActivePrimary(button)
        let decision = mappingEngine.handle(.buttonUp(button), settings: holdComboSettings)
        pendingReleaseDecisions[button] = decision
        if wasActivePrimary {
            pendingReleaseWasActivePrimary.insert(button)
        } else {
            pendingReleaseWasActivePrimary.remove(button)
        }
        return decision
    }

    func restoreLogicalPrimaryAfterBounce(_ button: MouseButton) {
        guard pendingReleaseWasActivePrimary.remove(button) != nil else {
            return
        }
        pendingReleaseDecisions[button] = nil
        _ = mappingEngine.handle(.buttonDown(button), settings: holdComboSettings)
    }

    private func process(
        _ mappingEvent: MappingEvent,
        event: CGEvent,
        mappingDecision decision: MappingDecision,
        activePrimaryBeforeDecision: MouseButton?
    ) -> Unmanaged<CGEvent>? {
        let comboExecuted = decision.consumesButtonAction || decision.shouldBlockOriginalInput

        if comboExecuted {
            let primary = activePrimaryBeforeDecision ?? mappingEngine.activePrimaryButton
            if let primary, let session = activeSessions[primary] {
                session.bounceWorkItem?.cancel()
                session.bounceWorkItem = nil
                session.transition(to: .consumedByCombo)
                buttonClickRecognizer.suppressAllActionsForCurrentPress(button: primary)
            }

            if case let .executeAction(action, _) = decision {
                buttonClickRecognizer.cancelAllTimers()
                DispatchQueue.main.async { [weak self] in
                    self?.actionRunner.run(action)
                }
                if action.alwaysBlocksOriginalScrollInput {
                    return nil
                }
            }

            switch mappingEvent {
            case let .buttonDown(button), let .buttonUp(button):
                if activeSessions[button] == nil {
                    buttonClickRecognizer.suppressAllActionsForCurrentPress(button: button)
                }
            default: break
            }

            return decision.shouldBlockOriginalInput ? nil : Unmanaged.passUnretained(event)
        }

        switch mappingEvent {
        case let .buttonDown(button):
            let isHoldComboPrimary = holdComboSettings.layer(for: button)?.enabled == true && button.canBeHoldComboPrimary

            if isHoldComboPrimary {
                guard let downCopy = event.copy() else {
                    fputs("[TapMouse] EventTapController: failed to copy down event\n", stderr)
                    return Unmanaged.passUnretained(event)
                }
                let session = PrimaryPressSession(button: button, downEvent: downCopy)
                activeSessions[button] = session
                scheduleWatchdog(for: session)
                _ = buttonClickRecognizer.buttonDown(button, event: event, defersLongHoldForCombo: true)
                return nil
            } else {
                let recognized = buttonClickRecognizer.buttonDown(button, event: event, defersLongHoldForCombo: false)
                return recognized ? nil : Unmanaged.passUnretained(event)
            }

        case let .buttonUp(button):
            if let session = activeSessions[button] {
                session.bounceWorkItem?.cancel()
                session.watchdogWorkItem?.cancel()
                let wasConsumed = session.state == .consumedByCombo
                session.transition(to: .closed)
                activeSessions[button] = nil

                if wasConsumed {
                    buttonClickRecognizer.cancel(button: button)
                    return nil
                } else {
                    let handledByAction = buttonClickRecognizer.buttonUp(button, event: event)
                    if !handledByAction {
                        postNativeClickTransaction(down: session.nativeDownEvent, up: event)
                    }
                    return nil
                }
            } else {
                let handled = buttonClickRecognizer.buttonUp(button, event: event)
                return handled ? nil : Unmanaged.passUnretained(event)
            }

        case .scroll:
            return Unmanaged.passUnretained(event)
        }
    }

    private func scheduleWatchdog(for session: PrimaryPressSession) {
        session.watchdogWorkItem?.cancel()
        let button = session.button
        let workItem = DispatchWorkItem { [weak self, weak session] in
            guard let self, let session, session.state != .closed else { return }
            if Date().timeIntervalSince(session.createdAt) > TapMouseConstants.primaryHoldWatchdogTimeout {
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
        mappingEngine.handle(.buttonUp(button), settings: holdComboSettings)
        if let session = activeSessions.removeValue(forKey: button) {
            session.bounceWorkItem?.cancel()
            session.watchdogWorkItem?.cancel()
            let wasConsumed = session.state == .consumedByCombo
            session.transition(to: .closed)
            if !wasConsumed, !session.didDrag, Date().timeIntervalSince(session.createdAt) < 1.0 {
                postNativeClickTransaction(down: session.nativeDownEvent, up: session.nativeDownEvent)
            }
        }
        buttonClickRecognizer.cancel(button: button)
    }

    private func postNativeClickTransaction(down: CGEvent, up: CGEvent) {
        down.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)
        up.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)

        let upLocation = up.location
        down.location = upLocation
        up.location = upLocation

        let downTime = down.timestamp
        if up.timestamp <= downTime {
            up.timestamp = downTime + TapMouseConstants.nativeClickTimestampOffset
        }

        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
    }

    private func postNativeDown(_ down: CGEvent) {
        guard let downCopy = down.copy() else {
            return
        }
        downCopy.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)
        downCopy.post(tap: .cgSessionEventTap)
    }

    func shouldNormalize(_ button: MouseButton) -> Bool {
        if holdComboSettings.layer(for: button)?.enabled == true, button.canBeHoldComboPrimary {
            return false
        }
        return buttonClickRecognizer.handles(button)
    }
}

private let eventTapCallback: CGEventTapCallBack = { proxy, type, event, userInfo in
    guard let userInfo else {
        return Unmanaged.passUnretained(event)
    }

    let controller = Unmanaged<EventTapController>
        .fromOpaque(userInfo)
        .takeUnretainedValue()
    return controller.handle(proxy: proxy, type: type, event: event)
}

private extension UserAction {
    var alwaysBlocksOriginalScrollInput: Bool {
        switch self {
        case let .catalogAction(actionId):
            actionId == "scroll_left" || actionId == "scroll_right"
        case .customShortcut, .openApp, .openURL, .shellCommand, .noAction:
            false
        }
    }
}
