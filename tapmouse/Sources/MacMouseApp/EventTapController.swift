import AppKit
import ApplicationServices
import Foundation
import MacMouseCore

// MARK: - Mouse Gesture State Machine

/*
 IDLE
   |
   | B1 DOWN
   v
 PENDING (Bắt đầu quan sát cử chỉ, hẹn giờ t1)
   |
   +----------------------+----------------------+----------------------+
   |                      |                      |
   | B1 UP < t1           | B2 DOWN < t1         | t = t1
   |                      |                      |
   v                      v                      v
 SHORT CLICK             COMBO               HOLD CHECK
   |                                             |
   | Double ON?                         +--------+--------+
   |                                    |                 |
   | YES                                | HOLD           | NO HOLD
   v                                    v                 v
 CLICK_PENDING                         HOLD          WAIT_COMBO
   |                                                       |
   +-------------------+                                   +----------+
   |                   |                                   |          |
   | B1 DOWN < t2      | t2 expires                       | B2 DOWN  | B1 UP
   v                   v                                   v          v
 SECOND_CLICK         SINGLE                             COMBO      CANCEL
   |
   | B1 UP
   v
 DOUBLE
 */

let tapMouseGeneratedEventTag = TapMouseConstants.eventSourceTag

enum PrimaryPressSessionState: Equatable {
    case pending
    case hold
    case waitCombo
    case clickPending
    case secondClick
    case consumedByCombo
    case closed
}

final class PrimaryPressSession {
    let button: MouseButton
    let nativeDownEvent: CGEvent
    let createdAt = Date()
    var nativeUpEvent: CGEvent?
    var t1WorkItem: DispatchWorkItem?
    var t2WorkItem: DispatchWorkItem?
    var longHoldWorkItem: DispatchWorkItem?
    var watchdogWorkItem: DispatchWorkItem?
    var didDrag = false
    var dragForwarded = false
    var longHoldFired = false
    private(set) var state: PrimaryPressSessionState = .pending

    init(button: MouseButton, downEvent: CGEvent) {
        self.button = button
        nativeDownEvent = downEvent
    }

    func transition(to newState: PrimaryPressSessionState) {
        guard state != .closed else { return }
        state = newState
    }

    func cancelAllTimers() {
        t1WorkItem?.cancel()
        t1WorkItem = nil
        t2WorkItem?.cancel()
        t2WorkItem = nil
        longHoldWorkItem?.cancel()
        longHoldWorkItem = nil
        watchdogWorkItem?.cancel()
        watchdogWorkItem = nil
    }
}

final class EventTapController {
    var holdComboSettings: HoldComboSettings
    private var mouseScrollSettings: MouseScrollSettings
    var buttonClickRecognizer: ButtonClickActionRecognizer
    let mappingEngine: MappingEngine
    private let actionRunner: ActionRunner
    var activeSessions: [MouseButton: PrimaryPressSession] = [:]
    // Bounce/chatter tracking (shared với path recognizer qua setting minimumDoubleClickInterval)
    var lastPrimaryUp: [MouseButton: (date: Date, location: CGPoint)] = [:]
    var bounceIgnoredPresses: Set<MouseButton> = []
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
            let reason = type == .tapDisabledByTimeout ? "timeout" : "user input"
            TapMouseFileLog.shared.write("Event tap disabled by \(reason) — events pass through raw until re-enabled")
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
            if let session = activeSessions[button] {
                guard !PressGestureExclusion.blocks(
                    incoming: .drag,
                    dragForwarded: session.dragForwarded,
                    comboConsumed: session.state == .consumedByCombo,
                    longHoldFired: session.longHoldFired
                ) else {
                    // Combo/Long Hold đã chiếm cú bấm → drag này thuộc về app, nuốt
                    return nil
                }
                if session.dragForwarded {
                    return Unmanaged.passUnretained(event)
                }
                // Chưa công nhận drag: chỉ post native down khi di chuyển THẬT
                // vượt ngưỡng. Rung tay nhỏ khi giữ B1 (khi nghiêng wheel) không
                // được mở menu sớm → mỗi cú chỉ ra một kết quả (drag→menu, B2→combo).
                let downLocation = session.nativeDownEvent.location
                let distance = hypot(event.location.x - downLocation.x, event.location.y - downLocation.y)
                guard distance >= TapMouseConstants.dragActivationDistance else {
                    return nil
                }
                session.didDrag = true
                session.dragForwarded = true
                postNativeDown(session.nativeDownEvent)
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
        // Ghi lại UP vật lý (trừ drag) để làm mốc chống nhiễu cho DOWN kế tiếp
        if case let .buttonUp(button) = mappingEvent, activeSessions[button]?.didDrag != true {
            lastPrimaryUp[button] = (date: Date(), location: event.location)
        }

        // B1 DOWN đến quá nhanh sau UP cuối ở cùng vị trí → nhiễu contact, bỏ qua cú bấm này
        if case let .buttonDown(button) = mappingEvent {
            bounceIgnoredPresses.remove(button)
            if shouldSuppressBounceDown(button, event: event) {
                bounceIgnoredPresses.insert(button)
                TapMouseFileLog.shared.write("FSM bounce-skip DOWN \(button.displayName)")
                return nil
            }
        }

        // B1 UP with active session → session state machine
        if case let .buttonUp(button) = mappingEvent, let session = activeSessions[button] {
            TapMouseFileLog.shared.write(
                "FSM UP \(button.displayName) state=\(session.state) drag=\(session.didDrag)"
                    + " dragForwarded=\(session.dragForwarded) longHold=\(session.longHoldFired)"
            )
            return handleSessionButtonUp(button, session: session, event: event)
        }

        // B1 DOWN with active session → only meaningful for clickPending (second click)
        if case let .buttonDown(button) = mappingEvent, let session = activeSessions[button] {
            TapMouseFileLog.shared.write("FSM DOWN \(button.displayName) state=\(session.state)")
            return handleSessionButtonDown(button, session: session, event: event)
        }

        // No session for this button → route through MappingEngine
        let activePrimaryBeforeDecision = mappingEngine.activePrimaryButton
        let decision = mappingEngine.handle(mappingEvent, settings: holdComboSettings)
        return processDecision(mappingEvent, event: event, decision: decision, activePrimaryBeforeDecision: activePrimaryBeforeDecision)
    }

    // MARK: - Session button UP

    private func handleSessionButtonUp(
        _ button: MouseButton,
        session: PrimaryPressSession,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if session.didDrag {
            session.cancelAllTimers()
            session.transition(to: .closed)
            activeSessions[button] = nil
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
                runSingleResolution(button: button, session: session, fallbackUpEvent: event)
            }
            return nil

        case .waitCombo:
            // B1 UP in WAIT_COMBO → CANCEL → replay native click
            let downEvent = session.nativeDownEvent
            closeSession(button)
            postNativeClickTransaction(down: downEvent, up: event)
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
                DispatchQueue.main.async { [weak self] in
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

    private func handleSessionButtonDown(
        _: MouseButton,
        session: PrimaryPressSession,
        event _: CGEvent
    ) -> Unmanaged<CGEvent>? {
        switch session.state {
        case .clickPending:
            // B1 DOWN < t2 → SECOND_CLICK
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

    private func handleShortClick(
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
            let workItem = DispatchWorkItem { [weak self] in
                self?.handleT2Expired(button: button)
            }
            session.t2WorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + t2, execute: workItem)
        } else {
            // Double OFF → fire single or replay native click
            TapMouseFileLog.shared.write("FSM short \(button.displayName) → single (double off)")
            runSingleResolution(button: button, session: session, fallbackUpEvent: session.nativeUpEvent)
        }
    }

    private func handleT2Expired(button: MouseButton) {
        guard let session = activeSessions[button], session.state == .clickPending else { return }
        session.t2WorkItem = nil
        TapMouseFileLog.shared.write("FSM t2 expired \(button.displayName) → single")
        runSingleResolution(button: button, session: session, fallbackUpEvent: nil)
    }

    /// Kết thúc 1 cú click bằng SINGLE: chạy single action, hoặc replay native click nếu không có action.
    private func runSingleResolution(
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
            DispatchQueue.main.async { [weak self] in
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

    // MARK: - t1 (tapActionDelay) timer

    private func scheduleT1(for session: PrimaryPressSession) {
        let button = session.button
        let t1 = holdComboSettings.timing.tapActionDelay
        let workItem = DispatchWorkItem { [weak self] in
            self?.handleT1Expired(button: button)
        }
        session.t1WorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + t1, execute: workItem)
    }

    private func handleT1Expired(button: MouseButton) {
        guard let session = activeSessions[button], session.state == .pending else { return }
        session.t1WorkItem = nil
        // t1 expired without buttonUp -> User is actively holding the button
        session.transition(to: .hold)
        TapMouseFileLog.shared.write("FSM t1 expired \(button.displayName) → hold")
    }

    // MARK: - longHoldDelay (Long Hold trigger) timer

    private func scheduleLongHold(for session: PrimaryPressSession) {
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

    private func handleLongHoldFired(button: MouseButton) {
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
    private func shouldSuppressBounceDown(_ button: MouseButton, event: CGEvent) -> Bool {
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

    private func processDecision(
        _ mappingEvent: MappingEvent,
        event: CGEvent,
        decision: MappingDecision,
        activePrimaryBeforeDecision: MouseButton?
    ) -> Unmanaged<CGEvent>? {
        let comboExecuted = decision.consumesButtonAction || decision.shouldBlockOriginalInput

        if comboExecuted {
            let primary = activePrimaryBeforeDecision ?? mappingEngine.activePrimaryButton
            if let primary, let session = activeSessions[primary] {
                if PressGestureExclusion.blocks(
                    incoming: .combo,
                    dragForwarded: session.dragForwarded,
                    comboConsumed: session.state == .consumedByCombo,
                    longHoldFired: session.longHoldFired
                ) {
                    // Một cơ chế khác đã chiếm cú bấm → KHÔNG chạy combo,
                    // event chạy native (vd. cuộn menu đang mở). Một cú = một kết quả.
                    TapMouseFileLog.shared.write("FSM combo suppressed — gesture already claimed (drag=\(session.dragForwarded) longHold=\(session.longHoldFired))")
                    return Unmanaged.passUnretained(event)
                }
                session.cancelAllTimers()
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
                _ = mappingEngine.handle(.buttonDown(button), settings: holdComboSettings)
                scheduleT1(for: session)
                scheduleLongHold(for: session)
                scheduleWatchdog(for: session)
                TapMouseFileLog.shared.write("FSM DOWN \(button.displayName) new session (blocked)")
                return nil
            } else {
                let recognized = buttonClickRecognizer.buttonDown(button, event: event, defersLongHoldForCombo: false)
                TapMouseFileLog.shared.write("FSM DOWN \(button.displayName) no-session path pass=\(!recognized)")
                return recognized ? nil : Unmanaged.passUnretained(event)
            }

        case let .buttonUp(button):
            // UP của cú DOWN vừa bị bỏ qua vì nhiễu → nuốt luôn, không chạy action nào
            if bounceIgnoredPresses.remove(button) != nil {
                TapMouseFileLog.shared.write("FSM UP \(button.displayName) swallowed (bounce pair)")
                return nil
            }
            if let session = activeSessions[button] {
                return handleSessionButtonUp(button, session: session, event: event)
            } else {
                let handled = buttonClickRecognizer.buttonUp(button, event: event)
                TapMouseFileLog.shared.write("FSM UP \(button.displayName) no-session handled=\(handled)")
                return handled ? nil : Unmanaged.passUnretained(event)
            }

        case .scroll:
            return Unmanaged.passUnretained(event)
        }
    }

    // MARK: - Session lifecycle

    private func closeSession(_ button: MouseButton) {
        guard let session = activeSessions.removeValue(forKey: button) else { return }
        session.cancelAllTimers()
        session.transition(to: .closed)
        _ = mappingEngine.handle(.buttonUp(button), settings: holdComboSettings)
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
        if let session = activeSessions.removeValue(forKey: button) {
            session.cancelAllTimers()
            let wasConsumed = session.state == .consumedByCombo
            session.transition(to: .closed)
            if !wasConsumed, !session.didDrag, Date().timeIntervalSince(session.createdAt) < 1.0 {
                postNativeClickTransaction(down: session.nativeDownEvent, up: session.nativeDownEvent)
            }
        }
        _ = mappingEngine.handle(.buttonUp(button), settings: holdComboSettings)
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

        TapMouseFileLog.shared.write(
            "FSM replay native click downUpGapMs=\((up.timestamp - down.timestamp) / 1_000_000)"
                + " at=(\(Int(upLocation.x)),\(Int(upLocation.y))) (up deferred)"
        )
        down.post(tap: .cgSessionEventTap)
        // KHÔNG post down+up atomic cùng một batch: AppKit (NSMenu) xử lý cả hai
        // trong cùng một run-loop pass → menu tracking thoát ngay khi vừa mở,
        // để lại menu "zombie" không nhận click đóng. Tách UP sang pass sau để
        // app xử lý DOWN trước (mở menu tracking bình thường) rồi mới nhận UP.
        DispatchQueue.main.asyncAfter(deadline: .now() + TapMouseConstants.nativeClickUpSplitDelay) {
            up.post(tap: .cgSessionEventTap)
        }
    }

    private func postNativeDown(_ down: CGEvent) {
        guard let downCopy = down.copy() else {
            return
        }
        downCopy.setIntegerValueField(.eventSourceUserData, value: tapMouseGeneratedEventTag)
        TapMouseFileLog.shared.write("FSM drag native down posted")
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
