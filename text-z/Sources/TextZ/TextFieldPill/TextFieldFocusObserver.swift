import AppKit
import ApplicationServices
import AppzFoundation
import Darwin
import Foundation

/// `AXSelectedTextRangeChanged` has no public SDK constant (unlike the
/// focused-element notification), so the string is spelled out here; it is
/// the notification AppKit text views post when the caret/selection moves.
private let selectedTextRangeChangedNotificationName = "AXSelectedTextRangeChanged"

/// `kAXBoundsAttribute` has no public SDK constant either, so the string is
/// spelled out here; elements that support it return an AXValue cgRect.
private let axBoundsAttributeName = "AXBounds"

private struct AXUIElementBox: @unchecked Sendable {
    let element: AXUIElement
}

private func textFieldPillAXCallback(
    _: AXObserver,
    _ element: AXUIElement,
    _ notification: CFString,
    _ refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    let owner = Unmanaged<TextFieldFocusObserver>.fromOpaque(refcon).takeUnretainedValue()
    let elementBox = AXUIElementBox(element: element)
    let notificationName = notification as String
    // Tag with the observed pid + generation in effect when the AX callback
    // fired (AXObserver sources run on the main runloop); the queued block
    // drops itself if the app switched meanwhile, so a stale Chrome callback
    // can never overwrite Mail's focused element.
    let tag = MainActor.assumeIsolated { owner.currentCallbackTag }
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            owner.handleAXNotification(
                element: elementBox.element,
                notificationName: notificationName,
                callbackPid: tag.pid,
                callbackGeneration: tag.generation
            )
        }
    }
}

/// Accessibility plumbing that reports when the frontmost app's focused element
/// is an editable text input, and where its caret is.
///
/// One `AXObserver` per frontmost pid (refreshed on app activation): it watches
/// `kAXFocusedUIElementChangedNotification` on the app element and
/// `kAXSelectedTextRangeChangedNotification` on the focused element. No polling.
/// Range-change callbacks are throttled to at most one per 250ms (trailing edge,
/// so the final caret position is always delivered).
@MainActor
final class TextFieldFocusObserver {
    struct SelectionInfo {
        var hasSelection: Bool
        var rect: CGRect?
    }

    /// Identity of a focused element: owning pid plus a stable hash of the
    /// AXUIElement (`CFHash`), so identity survives across re-evaluations
    /// that hand back a fresh element wrapper.
    struct FocusToken: Hashable {
        let pid: pid_t
        let elementHash: UInt
    }

    /// Immutable record of one left mouse down. Click refreshes carry the
    /// ticket they were scheduled for and must revalidate it before
    /// evaluating; a new click, `stop()`, or an unrelated focus change
    /// supersedes it.
    struct ClickTicket: Equatable {
        let point: CGPoint
        let pid: pid_t?
        let generation: UInt64
        let uptimeNanoseconds: UInt64
    }

    /// The single mouse anchor: click point plus when it was recorded and
    /// when it was last actually used as the chosen candidate. Expiry is
    /// 15s since last actual use (record time counts until first use).
    private struct MouseAnchor {
        var point: CGPoint
        var recordedUptime: DispatchTime
        var lastUsedUptime: DispatchTime
    }

    /// Wake-up staging key: pid plus the process's start time, so a recycled
    /// pid from a new process is staged again even if the terminate
    /// notification was missed.
    private struct WakeKey: Hashable {
        let pid: pid_t
        let startTimeSeconds: Int64
    }

    /// `(isTextInput, caretRectInAppKitCoordinates, focusedElementToken,
    /// selectedRangeLocation, clickQualified)` on the main queue.
    /// `clickQualified` is true when the element was qualified by a live
    /// click ticket (hit-tested element == focused element).
    var onFocusChange: ((Bool, CGRect?, FocusToken?, Int?, Bool) -> Void)?
    /// Fired when the focused element's text selection becomes non-empty
    /// (on every evaluate while selected) or collapses back to empty.
    var onSelectionChange: ((SelectionInfo) -> Void)?
    /// Fired only when the focused element's identity actually changes
    /// (before `onFocusChange` for that element), carrying the new element's
    /// token (nil when focus is lost), so consumers can reset per-element
    /// dismissal state. Re-evaluating the same element does not fire this.
    var onFocusedElementChanged: ((FocusToken?) -> Void)?
    /// Fired on every left mouse down with its click ticket.
    var onMouseDown: ((ClickTicket) -> Void)?

    private var selectedTextRangeChangedNotification: CFString {
        selectedTextRangeChangedNotificationName as CFString
    }

    private let rangeThrottleInterval: TimeInterval = 0.25

    private(set) var isRunning = false
    private var axObserver: AXObserver?
    private var appElement: AXUIElement?
    private var focusedElement: AXUIElement?
    private var observedPid: pid_t?
    private var lastRangeCallbackUptime: DispatchTime = .init(uptimeNanoseconds: 0)
    private var pendingRangeWorkItem: DispatchWorkItem?
    private var mouseAnchor: MouseAnchor?
    private var currentClickTicket: ClickTicket?
    private var clickGeneration: UInt64 = 0
    /// Bumped on AX-observer teardown (app switch/stop) so queued AX
    /// callbacks from the previous app are dropped as stale.
    private var observerGeneration: UInt64 = 0
    /// `passRetained` refcon for the live AXObserver; released exactly once
    /// in `teardownAXObserver`, so the refcon can never dangle.
    private var retainedRefcon: UnsafeMutableRawPointer?
    /// Element qualified by a click ticket (hit element == focused element,
    /// or selected by a ticket-valid refresh); cleared on new click and on
    /// unqualified elementidentity changes.
    private var clickQualifiedToken: FocusToken?
    private var lastDeliveredSelection = false
    private var mouseDownMonitors: [Any] = []
    /// Processes for which the `AXManualAccessibility` wake-up succeeded;
    /// Chromium only builds its renderer AX tree after such a signal.
    private var manualA11yAttemptedKeys: Set<WakeKey> = []
    /// Processes for which the stronger `AXEnhancedUserInterface` wake-up
    /// succeeded (only after a click-refresh found nothing).
    private var enhancedUIAttemptedKeys: Set<WakeKey> = []

    /// Tag for AX callbacks arriving right now.
    var currentCallbackTag: (pid: pid_t?, generation: UInt64) {
        (observedPid, observerGeneration)
    }

    private func token(for element: AXUIElement) -> FocusToken {
        FocusToken(
            pid: observedPid
                ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
                ?? 0,
            elementHash: UInt(CFHash(element))
        )
    }

    private var focusedToken: FocusToken? {
        focusedElement.map { token(for: $0) }
    }

    private func elementsEqual(_ lhs: AXUIElement?, _ rhs: AXUIElement?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): return true
        case let (lhs?, rhs?): return lhs == rhs
        default: return false
        }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleDidActivateApplication(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleDidTerminateApplication(_:)),
            name: NSWorkspace.didTerminateApplicationNotification,
            object: nil
        )
        if let localMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.recordMouseDown() }
            } else {
                Task { @MainActor [weak self] in self?.recordMouseDown() }
            }
            return event
        } {
            mouseDownMonitors.append(localMonitor)
        }
        if let globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.recordMouseDown() }
            } else {
                Task { @MainActor [weak self] in self?.recordMouseDown() }
            }
        } {
            mouseDownMonitors.append(globalMonitor)
        }
        refreshObserverForFrontmostApp()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        pendingRangeWorkItem?.cancel()
        pendingRangeWorkItem = nil
        for monitor in mouseDownMonitors {
            NSEvent.removeMonitor(monitor)
        }
        mouseDownMonitors = []
        mouseAnchor = nil
        currentClickTicket = nil
        clickGeneration &+= 1
        clickQualifiedToken = nil
        teardownAXObserver()
        observedPid = nil
    }

    deinit {
        // The AX refcon is `passRetained` and released in teardownAXObserver
        // (via stop()/app switch), so a live AXObserver always holds a valid
        // owner and the refcon can never dangle after deallocation.
    }

    // MARK: - App switching

    @objc private func handleDidActivateApplication(_: Notification) {
        refreshObserverForFrontmostApp()
    }

    /// Prune wake-up staging entries for the terminated pid so a recycled
    /// pid (a brand-new process) gets staged again.
    @objc private func handleDidTerminateApplication(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let pid = app.processIdentifier
        manualA11yAttemptedKeys = manualA11yAttemptedKeys.filter { $0.pid != pid }
        enhancedUIAttemptedKeys = enhancedUIAttemptedKeys.filter { $0.pid != pid }
        if pid == observedPid {
            refreshObserverForFrontmostApp()
        }
    }

    private func wakeKey(for pid: pid_t) -> WakeKey {
        var startTimeSeconds: Int64 = 0
        var mib: [Int32] = [Int32(CTL_KERN), Int32(KERN_PROC), Int32(KERN_PROC_PID), pid]
        var proc = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        if sysctl(&mib, 4, &proc, &size, nil, 0) == 0 {
            startTimeSeconds = Int64(proc.kp_proc.p_starttime.tv_sec)
        }
        return WakeKey(pid: pid, startTimeSeconds: startTimeSeconds)
    }

    private func refreshObserverForFrontmostApp() {
        guard isRunning else { return }
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            teardownAXObserver()
            focusedElement = nil
            observedPid = nil
            deliver(isTextInput: false, caretRect: nil, token: nil, rangeLocation: nil, clickQualified: false)
            return
        }

        if pid == observedPid, axObserver != nil {
            evaluateFocusedElement()
            return
        }

        teardownAXObserver()
        observedPid = pid
        focusedElement = nil

        // Never observe ourselves: the pill must not appear over TextZ's own UI.
        guard pid != ProcessInfo.processInfo.processIdentifier else {
            deliver(isTextInput: false, caretRect: nil, token: nil, rangeLocation: nil, clickQualified: false)
            return
        }

        let appElement = AXUIElementCreateApplication(pid)
        AXFocusResolver.applyTimeout(appElement)

        var observer: AXObserver?
        let refcon = Unmanaged.passRetained(self).toOpaque()
        retainedRefcon = refcon
        guard AXObserverCreate(pid, textFieldPillAXCallback, &observer) == .success,
              let observer
        else {
            // No Accessibility trust (yet): stay silent; the next activation
            // refresh retries creation. Balance the passRetained above.
            if let retainedRefcon {
                Unmanaged<TextFieldFocusObserver>.fromOpaque(retainedRefcon).release()
                self.retainedRefcon = nil
            }
            return
        }
        axObserver = observer
        self.appElement = appElement
        _ = AXObserverAddNotification(
            observer,
            appElement,
            kAXFocusedUIElementChangedNotification as CFString,
            refcon
        )
        CFRunLoopAddSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(observer),
            CFRunLoopMode.commonModes
        )

        enableManualAccessibility(pid: pid)
        evaluateFocusedElement()
    }

    /// Wake up Chromium/Electron renderer AX trees for `pid`: they are not
    /// built until an assistive client activates accessibility, so the app
    /// element's focused-element query returns nil for in-page inputs until
    /// this attribute is set. Sent once per pid; materialization is async
    /// (roughly 150-400ms), so callers must tolerate an initially empty tree.
    func enableManualAccessibility(pid: pid_t) {
        let key = wakeKey(for: pid)
        guard !manualA11yAttemptedKeys.contains(key) else { return }
        let appEl = AXUIElementCreateApplication(pid)
        AXFocusResolver.applyTimeout(appEl)
        let result = AXUIElementSetAttributeValue(
            appEl,
            "AXManualAccessibility" as CFString,
            kCFBooleanTrue
        )
        // Insert ONLY on success so a failed staging is retried next time.
        if result == .success {
            manualA11yAttemptedKeys.insert(key)
        }
        DebugLog.writePill("[pill] AXManualAccessibility pid=\(pid) err=\(result.rawValue)")
    }

    private func teardownAXObserver() {
        observerGeneration &+= 1
        pendingRangeWorkItem?.cancel()
        pendingRangeWorkItem = nil
        guard let axObserver else {
            if let retainedRefcon {
                Unmanaged<TextFieldFocusObserver>.fromOpaque(retainedRefcon).release()
                self.retainedRefcon = nil
            }
            return
        }
        if let focusedElement {
            _ = AXObserverRemoveNotification(
                axObserver,
                focusedElement,
                selectedTextRangeChangedNotification
            )
        }
        if let appElement {
            _ = AXObserverRemoveNotification(
                axObserver,
                appElement,
                kAXFocusedUIElementChangedNotification as CFString
            )
        }
        CFRunLoopRemoveSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(axObserver),
            CFRunLoopMode.commonModes
        )
        self.axObserver = nil
        appElement = nil
        focusedElement = nil
        clickQualifiedToken = nil
        // Balanced release of the passRetained refcon (exactly once: the
        // stored pointer is nilled here).
        if let retainedRefcon {
            Unmanaged<TextFieldFocusObserver>.fromOpaque(retainedRefcon).release()
            self.retainedRefcon = nil
        }
    }

    // MARK: - AX notifications

    func handleAXNotification(element: AXUIElement, notificationName: String, callbackPid: pid_t?, callbackGeneration: UInt64) {
        guard isRunning else { return }
        // Drop stale callbacks tagged for a previous observed app/generation.
        guard callbackPid == observedPid, callbackGeneration == observerGeneration else { return }
        // The frontmost app may have switched before this queued callback ran.
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           pid == ProcessInfo.processInfo.processIdentifier
        {
            return
        }
        if notificationName == "AXFocusedUIElementChanged" {
            setFocusedElement(element)
            lastRangeCallbackUptime = .now()
            evaluate(element)
        } else if notificationName == selectedTextRangeChangedNotificationName {
            handleSelectedTextRangeChanged(element: element, callbackPid: callbackPid, callbackGeneration: callbackGeneration)
        }
    }

    private func handleSelectedTextRangeChanged(element: AXUIElement, callbackPid: pid_t?, callbackGeneration: UInt64) {
        let now = DispatchTime.now()
        let elapsed = TimeInterval(now.uptimeNanoseconds &- lastRangeCallbackUptime.uptimeNanoseconds) / 1_000_000_000
        guard elapsed < rangeThrottleInterval else {
            lastRangeCallbackUptime = now
            evaluate(element)
            return
        }
        pendingRangeWorkItem?.cancel()
        // Evaluate the EVENT's element (not whatever is focused later), and
        // only if it is still the focused element when the trailing edge runs.
        let eventElement = element
        let workItem = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isRunning,
                      callbackPid == self.observedPid,
                      callbackGeneration == self.observerGeneration,
                      self.elementsEqual(self.focusedElement, eventElement)
                else { return }
                self.lastRangeCallbackUptime = .now()
                self.evaluate(eventElement)
            }
        }
        pendingRangeWorkItem = workItem
        DispatchQueue.main.asyncAfter(
            deadline: lastRangeCallbackUptime + rangeThrottleInterval,
            execute: workItem
        )
    }

    private func setFocusedElement(_ element: AXUIElement?) {
        // NOTE: a focus change deliberately does NOT clear the mouse anchor;
        // the anchor's own 15s-since-last-use expiry plus per-candidate
        // frame validation guard against misuse.
        let previous = focusedElement
        let identityChanged = !elementsEqual(previous, element)
        guard identityChanged else {
            // Same element re-evaluated: keep registration, qualification
            // and consumer dismissal state untouched.
            focusedElement = element
            return
        }
        if let previous, let axObserver {
            _ = AXObserverRemoveNotification(
                axObserver,
                previous,
                selectedTextRangeChangedNotification
            )
        }
        focusedElement = element
        if let element {
            AXFocusResolver.applyTimeout(element)
            if let axObserver, let retainedRefcon {
                _ = AXObserverAddNotification(
                    axObserver,
                    element,
                    selectedTextRangeChangedNotification,
                    retainedRefcon
                )
            }
        }
        let newToken = element.map { token(for: $0) }
        // Click-ticket qualification: a focus change caused by a recent click
        // qualifies only when the hit-tested element at the click point IS
        // the newly focused element. Any other focus change supersedes (and
        // cancels) the pending ticket; a qualifying one keeps it so the
        // scheduled click refresh still runs and re-affirms.
        if let newToken, clickQualifiedToken != newToken {
            var qualified = false
            if let ticket = currentClickTicket, ticketIsRecent(ticket),
               let hit = textElementAtLastClick(metrics: CaretPlacement.ScreenMetrics.current).element,
               token(for: hit) == newToken
            {
                qualified = true
            }
            if qualified {
                clickQualifiedToken = newToken
            } else {
                clickQualifiedToken = nil
                currentClickTicket = nil
                clickGeneration &+= 1
            }
        }
        if element == nil {
            clickQualifiedToken = nil
        }
        onFocusedElementChanged?(newToken)
    }

    private func ticketIsRecent(_ ticket: ClickTicket) -> Bool {
        let ageNanoseconds = DispatchTime.now().uptimeNanoseconds &- ticket.uptimeNanoseconds
        return ageNanoseconds <= 1_500_000_000
    }

    // MARK: - Evaluation

    private func isTextInputElement(_ element: AXUIElement) -> Bool {
        let role = stringAttribute(kAXRoleAttribute as CFString, of: element) ?? ""
        let subrole = stringAttribute(kAXSubroleAttribute as CFString, of: element)
        return TextInputClassifier.isTextInput(
            role: role,
            subrole: subrole,
            hasSettableValue: isSettable(kAXValueAttribute as CFString, of: element),
            hasSettableSelectedTextRange: isSettable(kAXSelectedTextRangeAttribute as CFString, of: element)
        )
    }

    private func isEditableRole(_ element: AXUIElement) -> Bool {
        guard let role = role(of: element) else { return false }
        return ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role)
    }

    private func clickInsideElementFrame(_ element: AXUIElement, metrics: CaretPlacement.ScreenMetrics) -> Bool? {
        guard let clickPoint = mouseAnchor?.point else { return nil }
        guard let primaryHeight = metrics.primaryHeight, let raw = axElementBounds(of: element),
              !(raw.width == 0 && raw.height == 0 && raw.origin == CGPoint.zero)
        else { return nil }
        var frames: [CGRect] = [CaretPlacement.appKitRect(fromAXRect: raw, primaryScreenHeight: primaryHeight)]
        let scale = metrics.backingScaleFactor(forAXRect: raw)
        if scale != 1, scale > 0 {
            frames.append(
                CaretPlacement.appKitRect(
                    fromAXRect: CaretPlacement.scaled(raw, by: 1 / scale),
                    primaryScreenHeight: primaryHeight
                )
            )
        }
        guard !frames.isEmpty else { return nil }
        return frames.contains { $0.insetBy(dx: -6, dy: -6).contains(clickPoint) }
    }

    func refreshFocusedElementAfterClick(ticket: ClickTicket) {
        // Revalidate the immutable ticket before evaluating anything: a new
        // click, stop(), or an unrelated focus change supersedes it.
        guard isRunning, ticket == currentClickTicket else {
            DebugLog.writePill("[pill-refresh] outcome=none role=-")
            return
        }
        let frontmostPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let frontmostPid {
            enableManualAccessibility(pid: frontmostPid)
        }
        if let pid = frontmostPid, pid != observedPid {
            refreshObserverForFrontmostApp()
            DebugLog.writePill("[pill-refresh] outcome=none role=-")
            return
        }
        let metrics = CaretPlacement.ScreenMetrics.current
        let systemW = systemFocusedElement()
        let hit = textElementAtLastClick(metrics: metrics)
        let appQ: AXUIElement?
        if let appElement {
            appQ = copyFocusedElement(from: appElement)
        } else if let frontmostPid {
            let temporaryAppElement = AXUIElementCreateApplication(frontmostPid)
            AXFocusResolver.applyTimeout(temporaryAppElement)
            appQ = copyFocusedElement(from: temporaryAppElement)
        } else {
            appQ = nil
        }
        let known = focusedElement
        var candidates: [(element: AXUIElement, source: String)] = []
        // Hit-tested element FIRST: it is the qualifying element for this
        // click ticket (preserves Chromium nil-frame behavior).
        if let hitElement = hit.element {
            candidates.append((element: hitElement, source: "hit"))
        }
        if let systemW {
            candidates.append((element: systemW, source: "system"))
            if let inner = innerFocusedElement(of: systemW) {
                candidates.append((element: inner, source: "system"))
            }
        }
        if let appQ {
            candidates.append((element: appQ, source: "queried"))
            if let inner = innerFocusedElement(of: appQ) {
                candidates.append((element: inner, source: "queried"))
            }
        }
        if let known {
            candidates.append((element: known, source: "known"))
        }
        for (element, source) in candidates {
            if source == "hit", !isEditableRole(element) { continue }
            guard isTextInputElement(element) else { continue }
            // Frame rule: a readable frame requires the click inside it
            // (inflated 6pt); a nil frame accepts ONLY hit-test and
            // system-wide sources (queried/known still require a frame).
            // This protects the working Chromium path, whose in-page inputs
            // often report no frame but hit-test/system-wide find them.
            let insideFrame = clickInsideElementFrame(element, metrics: metrics)
            if insideFrame == false { continue }
            if insideFrame == nil, source != "hit", source != "system" { continue }
            let range = copySelectedRange(of: element)
            guard let caret = caretRect(of: element, metrics: metrics, range: range) else { continue }
            if !elementsEqual(focusedElement, element) {
                setFocusedElement(element)
            }
            // Selected under a valid click ticket: this element (the hit
            // element when it wins, as tried first) is click-qualified.
            let selectedToken = token(for: element)
            clickQualifiedToken = selectedToken
            lastRangeCallbackUptime = .now()
            deliverSelection(for: element, metrics: metrics, range: range)
            deliver(isTextInput: true, caretRect: caret, token: selectedToken, rangeLocation: range.map { Int($0.location) }, clickQualified: true)
            let role = stringAttribute(kAXRoleAttribute as CFString, of: element) ?? ""
            DebugLog.writePill("[pill-refresh] outcome=\(source) role=\(role.isEmpty ? "-" : role)")
            return
        }
        let systemRole = systemW.flatMap { stringAttribute(kAXRoleAttribute as CFString, of: $0) }
        let systemRoleText: String = {
            guard let systemRole, !systemRole.isEmpty else { return "-" }
            return systemRole
        }()
        DebugLog.writePill("[pill-refresh] outcome=none role=\(systemRoleText)")
        // EUI staging: if the tree still did not materialize (we hit-tested
        // through a web area, or the system-wide query found nothing), send
        // the VoiceOver signal Chrome honors, then retry once shortly after.
        let wakeKey = frontmostPid.map { wakeKey(for: $0) }
        guard let frontmostPid, let wakeKey, !enhancedUIAttemptedKeys.contains(wakeKey),
              hit.sawWebArea || systemW == nil
        else { return }
        let result = AppzAX.stageEnhancedUI(pid: frontmostPid)
        // Insert ONLY on success so a failed staging is retried next click.
        if result == .success {
            enhancedUIAttemptedKeys.insert(wakeKey)
        }
        DebugLog.writePill("[pill] AXEnhancedUserInterface pid=\(frontmostPid) err=\(result.rawValue)")
        // EUI retry likewise bound to its ticket.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            MainActor.assumeIsolated {
                guard self?.isRunning == true, self?.currentClickTicket == ticket else { return }
                self?.refreshFocusedElementAfterClick(ticket: ticket)
            }
        }
    }

    private func evaluateFocusedElement() {
        guard isRunning, let appElement else { return }
        guard let focused = copyFocusedElement(from: appElement) else {
            setFocusedElement(nil)
            deliver(isTextInput: false, caretRect: nil, token: nil, rangeLocation: nil, clickQualified: false)
            return
        }
        setFocusedElement(focused)
        lastRangeCallbackUptime = .now()
        evaluate(focused)
    }

    private func evaluate(_ element: AXUIElement) {
        guard isRunning else { return }
        let metrics = CaretPlacement.ScreenMetrics.current
        let range = copySelectedRange(of: element)
        deliverSelection(for: element, metrics: metrics, range: range)
        let role = stringAttribute(kAXRoleAttribute as CFString, of: element) ?? ""
        let subrole = stringAttribute(kAXSubroleAttribute as CFString, of: element)
        let isTextInput = TextInputClassifier.isTextInput(
            role: role,
            subrole: subrole,
            hasSettableValue: isSettable(kAXValueAttribute as CFString, of: element),
            hasSettableSelectedTextRange: isSettable(kAXSelectedTextRangeAttribute as CFString, of: element)
        )
        let elementToken = token(for: element)
        let qualified = elementsEqual(focusedElement, element) && clickQualifiedToken == elementToken
        guard isTextInput else {
            deliver(isTextInput: false, caretRect: nil, token: elementToken, rangeLocation: range.map { Int($0.location) }, clickQualified: qualified)
            return
        }
        deliver(isTextInput: true, caretRect: caretRect(of: element, metrics: metrics, range: range), token: elementToken, rangeLocation: range.map { Int($0.location) }, clickQualified: qualified)
    }

    /// Reports a non-empty text selection on `element` (with its rect in
    /// AppKit coordinates) on every call while selected, and a single
    /// collapsed notification when the selection empties after having been
    /// reported. Runs regardless of text-input classification.
    private func deliverSelection(for element: AXUIElement, metrics: CaretPlacement.ScreenMetrics, range: CFRange?) {
        guard isRunning else { return }
        guard let range, range.length > 0 else {
            if lastDeliveredSelection {
                lastDeliveredSelection = false
                onSelectionChange?(SelectionInfo(hasSelection: false, rect: nil))
            }
            return
        }
        let raw = axBoundsForRange(range, of: element)
        func convert(_ rawRect: CGRect?) -> CGRect? {
            guard let rawRect, !(rawRect.width == 0 && rawRect.height == 0 && rawRect.origin == CGPoint.zero)
            else { return nil }
            return metrics.appKitRect(fromAXRect: rawRect)
        }
        let scale = raw.map { metrics.backingScaleFactor(forAXRect: $0) } ?? metrics.backingScaleFactor
        var candidates: [CGRect?] = [convert(raw)]
        if scale != 1, scale > 0, let raw {
            candidates.append(convert(CaretPlacement.scaled(raw, by: 1 / scale)))
        }
        var rect = CaretPlacement.firstUsable(candidates, screenFrames: metrics.frames)
        if rect == nil {
            rect = caretRect(of: element, metrics: metrics, range: range)
        }
        if rect == nil, let anchorRect = validMouseAnchorRect() {
            // Same anchor, same expiry rule as the caret path.
            rect = anchorRect
            renewMouseAnchorUse()
        }
        lastDeliveredSelection = true
        onSelectionChange?(SelectionInfo(hasSelection: true, rect: rect))
    }

    private func caretRect(of element: AXUIElement, metrics: CaretPlacement.ScreenMetrics, range: CFRange?) -> CGRect? {
        guard let range else {
            // No selected-range attribute (some web inputs): fall back to the
            // element's own frame so the pill still anchors at the field.
            let elementBounds = axElementBounds(of: element)
            let scale = elementBounds.map { metrics.backingScaleFactor(forAXRect: $0) } ?? metrics.backingScaleFactor
            func centerOK(_ rawRect: CGRect) -> Bool {
                guard let elementBounds,
                      !(elementBounds.width == 0 && elementBounds.height == 0 && elementBounds.origin == CGPoint.zero)
                else { return true }
                return elementBounds.insetBy(dx: -24, dy: -24)
                    .contains(CGPoint(x: rawRect.midX, y: rawRect.midY))
            }
            func convertRaw(_ raw: CGRect?) -> CGRect? {
                guard let raw, !(raw.width == 0 && raw.height == 0 && raw.origin == CGPoint.zero)
                else { return nil }
                return metrics.appKitRect(fromAXRect: raw)
            }
            var candidates: [CGRect?] = []
            if let markerBounds = webMarkerBounds(of: element), centerOK(markerBounds) {
                candidates.append(convertRaw(markerBounds))
            }
            candidates.append(convertRaw(elementBounds))
            if scale != 1, scale > 0, let elementBounds, centerOK(elementBounds) {
                candidates.append(convertRaw(CaretPlacement.scaled(elementBounds, by: 1 / scale)))
            }
            candidates.append(validMouseAnchorRect())
            let chosen = CaretPlacement.firstUsable(
                candidates,
                screenFrames: metrics.frames
            )
            if let chosen { renewMouseAnchorUseIfChosen(chosen) }
            DebugLog.writePill("[pill] range=(nil) ax=nil elem=\(elementBounds.map { NSStringFromRect($0) } ?? "nil") chosen=\(chosen.map { NSStringFromRect($0) } ?? "nil")"
            )
            return chosen
        }
        let loc = range.location
        // Element's raw AX frame, fetched once: used to validate that range /
        // text-marker caret rects actually land inside this field (Chromium
        // reports garbage caret rects such as x=0, width=0 for web inputs).
        let rawFrame = axElementBounds(of: element)
        func centerOK(_ rawRect: CGRect) -> Bool {
            guard let rawFrame,
                  !(rawFrame.width == 0 && rawFrame.height == 0 && rawFrame.origin == CGPoint.zero)
            else { return true }
            return rawFrame.insetBy(dx: -24, dy: -24)
                .contains(CGPoint(x: rawRect.midX, y: rawRect.midY))
        }
        // 1. AXBoundsForRange for the empty range at the caret (current behaviour).
        let rawEmptyRange = axBoundsForRange(CFRangeMake(loc, 0), of: element)
        let rawLen1 = axBoundsForRange(CFRangeMake(loc, 1), of: element)
        let scale = rawFrame.map { metrics.backingScaleFactor(forAXRect: $0) } ?? metrics.backingScaleFactor
        let needsInverseScale = scale != 1 && scale > 0

        func convert(_ raw: CGRect?) -> CGRect? {
            guard let raw, !(raw.width == 0 && raw.height == 0 && raw.origin == CGPoint.zero)
            else { return nil }
            return metrics.appKitRect(fromAXRect: raw)
        }
        func convertInverseScaled(_ raw: CGRect?) -> CGRect? {
            guard let raw, needsInverseScale else { return nil }
            return convert(CaretPlacement.scaled(raw, by: 1 / scale))
        }

        // Ordered candidates (AppKit coordinates); first usable wins. When
        // none is usable we return nil so the controller hides the pill
        // rather than showing it clamped to a screen corner. Range and
        // text-marker rects are skipped when their center falls outside the
        // element frame inflated by 24pt.
        var candidates: [CGRect?] = []
        if let rawEmptyRange, centerOK(rawEmptyRange) {
            candidates.append(convert(rawEmptyRange))
        }
        if let rawLen1, centerOK(rawLen1) {
            candidates.append(convert(rawLen1))
        }
        if loc > 0, let rawPrev = axBoundsForRange(CFRangeMake(max(loc - 1, 0), 1), of: element),
           centerOK(rawPrev)
        {
            candidates.append(convert(rawPrev))
        }
        if let markerBounds = webMarkerBounds(of: element), centerOK(markerBounds) {
            candidates.append(convert(markerBounds))
        }
        // Retina pixel-coordinate variant of candidate 1, held to the same
        // centerOK validation as every other range candidate.
        if let rawEmptyRange, centerOK(rawEmptyRange) {
            candidates.append(convertInverseScaled(rawEmptyRange))
        }
        // Fallback anchor: the element's own frame.
        let elementBounds = rawFrame
        candidates.append(convert(elementBounds))
        if let elementBounds, centerOK(elementBounds) {
            candidates.append(convertInverseScaled(elementBounds))
        }
        candidates.append(validMouseAnchorRect())

        let chosen = CaretPlacement.firstUsable(
            candidates,
            screenFrames: metrics.frames
        )
        if let chosen { renewMouseAnchorUseIfChosen(chosen) }
        DebugLog.writePill("[pill] range=(\(range.location),\(range.length)) "
                + "ax=\(rawEmptyRange.map { NSStringFromRect($0) } ?? "nil") "
                + "ax1=\(rawLen1.map { NSStringFromRect($0) } ?? "nil") "
                + "elem=\(elementBounds.map { NSStringFromRect($0) } ?? "nil") "
                + "chosen=\(chosen.map { NSStringFromRect($0) } ?? "nil")"
        )
        return chosen
    }

    /// Element's AX role string (`kAXRoleAttribute`), if readable.
    private func role(of element: AXUIElement) -> String? {
        stringAttribute(kAXRoleAttribute as CFString, of: element)
    }

    /// System-wide focused element. Chromium populates this for in-page
    /// inputs even when the per-app query lags behind, once its AX tree
    /// exists. The result gets a short messaging timeout before any
    /// attribute reads on it.
    private func systemFocusedElement() -> AXUIElement? {
        AXFocusResolver.systemWideFocusedElement()
    }

    /// For a web area, its focused descendant (the actual in-page input).
    private func innerFocusedElement(of el: AXUIElement) -> AXUIElement? {
        guard role(of: el) == "AXWebArea" else { return nil }
        return copyFocusedElement(from: el)
    }

    /// Hit-test the last click position and walk up to a text input.
    /// `hitRole` is the deepest (hit) element's role; `sawWebArea` records
    /// whether the hit or any ancestor was a web area (a Chromium page).
    private func textElementAtLastClick(metrics: CaretPlacement.ScreenMetrics) -> (element: AXUIElement?, hitRole: String?, sawWebArea: Bool) {
        guard let clickPoint = mouseAnchor?.point, let primaryHeight = metrics.primaryHeight else { return (nil, nil, false) }
        let systemWide = AXUIElementCreateSystemWide()
        AXFocusResolver.applyTimeout(systemWide)
        var hit: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(
            systemWide,
            Float(clickPoint.x),
            Float(primaryHeight - clickPoint.y),
            &hit
        )
        guard status == .success, let hit else { return (nil, nil, false) }
        let stopRoles: Set = [
            "AXButton", "AXLink", "AXMenuItem", "AXMenuBarItem",
            "AXCheckBox", "AXRadioButton", "AXPopUpButton"
        ]
        let deepestHitRole = role(of: hit)
        var sawWebArea = false
        var current = hit
        // Examine the hit itself plus at most 8 parents.
        for _ in 0 ..< 9 {
            AXFocusResolver.applyTimeout(current)
            let currentRole = role(of: current)
            if currentRole == "AXWebArea" { sawWebArea = true }
            if let currentRole, stopRoles.contains(currentRole) {
                return (nil, deepestHitRole, sawWebArea)
            }
            // Hit-test acceptance requires a true editable role; container roles (AXGroup/AXWebArea/...) never qualify from hit-testing alone.
            if isEditableRole(current) {
                return (current, deepestHitRole, sawWebArea)
            }
            var parentRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parentRef) == .success,
                  let parent = AccessibilityAttributeCasting.element(from: parentRef)
            else { break }
            current = parent
        }
        return (nil, deepestHitRole, sawWebArea)
    }

    /// Real Chromium caret rect via the text-marker pair, in RAW AX
    /// top-left coordinates. `AXBoundsForRange` is garbage for web inputs,
    /// while `AXSelectedTextMarkerRange` + `AXBoundsForTextMarkerRange`
    /// returns the true caret bounds; a zero rect means no answer.
    private func webMarkerBounds(of element: AXUIElement) -> CGRect? {
        var marker: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXSelectedTextMarkerRange" as CFString, &marker) == .success,
              let marker
        else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
                  element,
                  "AXBoundsForTextMarkerRange" as CFString,
                  marker,
                  &result
              ) == .success, let axValue = AccessibilityAttributeCasting.value(from: result),
              AXValueGetType(axValue) == .cgRect
        else { return nil }
        var bounds = CGRect.zero
        guard AXValueGetValue(axValue, .cgRect, &bounds) else { return nil }
        return bounds == .zero ? nil : bounds
    }

    /// Raw AX rect from the `AXBoundsForRange` parameterized attribute.
    private func axBoundsForRange(_ range: CFRange, of element: AXUIElement) -> CGRect? {
        var rangeValue = range
        guard let parameter = AXValueCreate(.cfRange, &rangeValue) else { return nil }
        var result: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            parameter,
            &result
        )
        guard status == .success,
              let axValue = AccessibilityAttributeCasting.value(from: result),
              AXValueGetType(axValue) == .cgRect
        else { return nil }
        var bounds = CGRect.zero
        guard AXValueGetValue(axValue, .cgRect, &bounds) else { return nil }
        return bounds
    }

    /// Raw AX rect of the element's own frame (`kAXBoundsAttribute`).
    private func axElementBounds(of element: AXUIElement) -> CGRect? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, axBoundsAttributeName as CFString, &value) == .success,
              let axValue = AccessibilityAttributeCasting.value(from: value),
              AXValueGetType(axValue) == .cgRect
        else { return nil }
        var bounds = CGRect.zero
        guard AXValueGetValue(axValue, .cgRect, &bounds) else { return nil }
        return bounds
    }

    private func recordMouseDown() {
        let point = NSEvent.mouseLocation
        let now = DispatchTime.now()
        mouseAnchor = MouseAnchor(point: point, recordedUptime: now, lastUsedUptime: now)
        clickGeneration &+= 1
        let ticket = ClickTicket(
            point: point,
            pid: NSWorkspace.shared.frontmostApplication?.processIdentifier,
            generation: clickGeneration,
            uptimeNanoseconds: now.uptimeNanoseconds
        )
        currentClickTicket = ticket
        // A new click supersedes any previous qualification until this
        // ticket's refresh (or the focus-change hit-test) re-qualifies.
        clickQualifiedToken = nil
        onMouseDown?(ticket)
    }

    /// The one mouse-anchor rect, when unexpired (15s since last ACTUAL use;
    /// record time until first use). Pure check: constructing a candidate
    /// never renews the anchor — renewal happens only when the anchor rect
    /// is the chosen candidate (`renewMouseAnchorUseIfChosen`).
    private func validMouseAnchorRect() -> CGRect? {
        guard let mouseAnchor else { return nil }
        let elapsedSinceUsed = TimeInterval(
            DispatchTime.now().uptimeNanoseconds &- mouseAnchor.lastUsedUptime.uptimeNanoseconds
        ) / 1_000_000_000
        guard elapsedSinceUsed <= 15 else { return nil }
        return CGRect(origin: mouseAnchor.point, size: CGSize(width: 0, height: 0))
    }

    private func renewMouseAnchorUse() {
        mouseAnchor?.lastUsedUptime = DispatchTime.now()
    }

    private func renewMouseAnchorUseIfChosen(_ chosen: CGRect) {
        guard let anchorRect = validMouseAnchorRect(), chosen == anchorRect else { return }
        renewMouseAnchorUse()
    }

    private func deliver(isTextInput: Bool, caretRect: CGRect?, token: FocusToken?, rangeLocation: Int?, clickQualified: Bool) {
        guard isRunning else { return }
        onFocusChange?(isTextInput, caretRect, token, rangeLocation, clickQualified)
    }

    // MARK: - AX attribute helpers

    private func stringAttribute(_ attribute: CFString, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? String
    }

    private func isSettable(_ attribute: CFString, of element: AXUIElement) -> Bool {
        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(element, attribute, &settable) == .success else { return false }
        return settable.boolValue
    }

    private func copyFocusedElement(from appElement: AXUIElement) -> AXUIElement? {
        AXFocusResolver.focusedElement(in: appElement)
    }

    private func copySelectedRange(of element: AXUIElement) -> CFRange? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success
        else { return nil }
        return AccessibilityAttributeCasting.range(from: value)
    }
}
