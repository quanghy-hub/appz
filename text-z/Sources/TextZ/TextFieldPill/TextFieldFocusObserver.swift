import AppKit
import ApplicationServices
import AppzFoundation
import Darwin
import Foundation

/// `AXSelectedTextRangeChanged` has no public SDK constant (unlike the
/// focused-element notification), so the string is spelled out here; it is
/// the notification AppKit text views post when the caret/selection moves.
let selectedTextRangeChangedNotificationName = "AXSelectedTextRangeChanged"

/// `kAXBoundsAttribute` has no public SDK constant either, so the string is
/// spelled out here; elements that support it return an AXValue cgRect.
let axBoundsAttributeName = "AXBounds"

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
    struct MouseAnchor {
        var point: CGPoint
        var recordedUptime: DispatchTime
        var lastUsedUptime: DispatchTime
    }

    /// Wake-up staging key: pid plus the process's start time, so a recycled
    /// pid from a new process is staged again even if the terminate
    /// notification was missed.
    struct WakeKey: Hashable {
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

    var selectedTextRangeChangedNotification: CFString {
        selectedTextRangeChangedNotificationName as CFString
    }

    let rangeThrottleInterval: TimeInterval = 0.25

    private(set) var isRunning = false
    var axObserver: AXObserver?
    var appElement: AXUIElement?
    var focusedElement: AXUIElement?
    var observedPid: pid_t?
    var lastRangeCallbackUptime: DispatchTime = .init(uptimeNanoseconds: 0)
    var pendingRangeWorkItem: DispatchWorkItem?
    var mouseAnchor: MouseAnchor?
    var currentClickTicket: ClickTicket?
    var clickGeneration: UInt64 = 0
    /// Bumped on AX-observer teardown (app switch/stop) so queued AX
    /// callbacks from the previous app are dropped as stale.
    var observerGeneration: UInt64 = 0
    /// `passRetained` refcon for the live AXObserver; released exactly once
    /// in `teardownAXObserver`, so the refcon can never dangle.
    var retainedRefcon: UnsafeMutableRawPointer?
    /// Element qualified by a click ticket (hit element == focused element,
    /// or selected by a ticket-valid refresh); cleared on new click and on
    /// unqualified elementidentity changes.
    var clickQualifiedToken: FocusToken?
    var lastDeliveredSelection = false
    var mouseDownMonitors: [Any] = []
    /// Processes for which the `AXManualAccessibility` wake-up succeeded;
    /// Chromium only builds its renderer AX tree after such a signal.
    var manualA11yAttemptedKeys: Set<WakeKey> = []
    /// Processes for which the stronger `AXEnhancedUserInterface` wake-up
    /// succeeded (only after a click-refresh found nothing).
    var enhancedUIAttemptedKeys: Set<WakeKey> = []

    /// Tag for AX callbacks arriving right now.
    var currentCallbackTag: (pid: pid_t?, generation: UInt64) {
        (observedPid, observerGeneration)
    }

    func token(for element: AXUIElement) -> FocusToken {
        FocusToken(
            pid: observedPid
                ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
                ?? 0,
            elementHash: UInt(CFHash(element))
        )
    }

    var focusedToken: FocusToken? {
        focusedElement.map { token(for: $0) }
    }

    func elementsEqual(_ lhs: AXUIElement?, _ rhs: AXUIElement?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): true
        case let (lhs?, rhs?): lhs == rhs
        default: false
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

    func wakeKey(for pid: pid_t) -> WakeKey {
        var startTimeSeconds: Int64 = 0
        var mib: [Int32] = [Int32(CTL_KERN), Int32(KERN_PROC), Int32(KERN_PROC_PID), pid]
        var proc = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        if sysctl(&mib, 4, &proc, &size, nil, 0) == 0 {
            startTimeSeconds = Int64(proc.kp_proc.p_starttime.tv_sec)
        }
        return WakeKey(pid: pid, startTimeSeconds: startTimeSeconds)
    }

    func refreshObserverForFrontmostApp() {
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
}
