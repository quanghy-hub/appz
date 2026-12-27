import AppKit
import Foundation

/// Owns the focus observer + pill panel for the text-field pill.
///
/// Lifecycle: `start()` installs the AX observer, `stop()` tears everything
/// down (no observers, no monitors, panel hidden). Escape hides the pill and
/// dismisses it for the current element+caret until focus or selection changes.
/// A dragged-to position is pinned: it is persisted in UserDefaults and kept
/// across elements, focus loss, stop/start and app relaunches. Esc once hides
/// the pill (position kept); Esc again while hidden forgets the pinned
/// position and returns to caret-following.
@MainActor
final class TextFieldPillController {
    private let showClipboardAction: () -> Void
    private let toggleDictationAction: () -> Void
    private let pasteNewestAction: (() -> Void)?
    private let blockedBundleIDs: () -> [String]
    private let focusObserver = TextFieldFocusObserver()
    private let panel = TextFieldPillPanel()

    /// Escape dismissal keyed by (element token, caret range location):
    /// same element with the caret within a few characters/points counts as
    /// dismissed, instead of bit-exact caret-rect equality.
    private struct DismissalKey {
        var token: TextFieldFocusObserver.FocusToken?
        var rangeLocation: Int?
        var caretRect: CGRect?
    }

    private(set) var isRunning = false
    private var currentCaretRect: CGRect?
    private var currentToken: TextFieldFocusObserver.FocusToken?
    private var currentRangeLocation: Int?
    /// Token of the element the pill was last actually shown for.
    private var shownToken: TextFieldFocusObserver.FocusToken?
    private var dismissedKey: DismissalKey?
    private var pinnedOrigin: CGPoint?
    private var lastClickUptime: DispatchTime?
    private var currentClickTicket: TextFieldFocusObserver.ClickTicket?
    /// Token whose pill Esc#1 dismissed; Esc#2 (forget pin) requires this to
    /// still equal the current element (and `shownToken`).
    private var escDismissedToken: TextFieldFocusObserver.FocusToken?
    private var localKeyMonitor: Any?
    private var globalKeyMonitor: Any?

    init(
        showClipboard: @escaping () -> Void,
        toggleDictation: @escaping () -> Void,
        pasteNewest: (() -> Void)? = nil,
        blockedBundleIDs: @escaping () -> [String] = { [] }
    ) {
        showClipboardAction = showClipboard
        toggleDictationAction = toggleDictation
        pasteNewestAction = pasteNewest
        self.blockedBundleIDs = blockedBundleIDs

        if UserDefaults.standard.object(forKey: "pillPinnedOriginX") != nil,
           UserDefaults.standard.object(forKey: "pillPinnedOriginY") != nil
        {
            pinnedOrigin = CGPoint(
                x: UserDefaults.standard.double(forKey: "pillPinnedOriginX"),
                y: UserDefaults.standard.double(forKey: "pillPinnedOriginY")
            )
        }

        panel.onClipboardHistory = { [weak self] in
            guard let self else { return }
            hidePanel()
            showClipboardAction()
        }
        panel.onPasteNewest = { [weak self] in
            guard let self else { return }
            hidePanel()
            pasteNewestAction?()
        }
        panel.onDictate = { [weak self] in
            guard let self else { return }
            hidePanel()
            toggleDictationAction()
        }
        panel.onDragEnded = { [weak self] origin in
            guard let self else { return }
            pinnedOrigin = origin
            UserDefaults.standard.set(origin.x, forKey: "pillPinnedOriginX")
            UserDefaults.standard.set(origin.y, forKey: "pillPinnedOriginY")
            DebugLog.write("[pill] pinned origin saved (\(origin.x), \(origin.y))")
        }

        focusObserver.onFocusedElementChanged = { [weak self] newToken in
            guard let self else { return }
            // Observer fires this ONLY on element identity change, so a
            // re-evaluation of the same element never resets dismissal here.
            dismissedKey = nil
            escDismissedToken = nil
            if newToken != shownToken {
                shownToken = nil
            }
            currentToken = newToken
            currentRangeLocation = nil
            if newToken == nil {
                currentCaretRect = nil
            }
            // Element changed: hide now; handleFocusChange re-shows only if
            // the new element is click-qualified.
            if panel.isVisible {
                hidePanel()
            }
        }
        focusObserver.onFocusChange = { [weak self] isTextInput, caretRect, token, rangeLocation, clickQualified in
            self?.handleFocusChange(isTextInput: isTextInput, caretRect: caretRect, token: token, rangeLocation: rangeLocation, clickQualified: clickQualified)
        }
        focusObserver.onMouseDown = { [weak self] ticket in
            self?.handleMouseDown(ticket: ticket)
        }
    }

    /// Pure blocklist predicate (testable without a running target app).
    static func isBundleBlocked(_ bundleID: String?, blocked: [String]) -> Bool {
        guard let bundleID else { return false }
        return blocked.contains(bundleID)
    }

    private func bundleID(for pid: pid_t) -> String? {
        NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }

    /// Shows recording state on the pill's dictate button.
    func setDictationActive(_ active: Bool) {
        panel.setDictationActive(active)
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        focusObserver.start()
        installEscapeMonitors()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        focusObserver.stop()
        removeEscapeMonitors()
        dismissedKey = nil
        currentCaretRect = nil
        currentToken = nil
        currentRangeLocation = nil
        shownToken = nil
        lastClickUptime = nil
        currentClickTicket = nil
        escDismissedToken = nil
        panel.hide()
    }

    // MARK: - Focus callbacks

    private func handleFocusChange(
        isTextInput: Bool,
        caretRect: CGRect?,
        token: TextFieldFocusObserver.FocusToken?,
        rangeLocation: Int?,
        clickQualified: Bool
    ) {
        guard isRunning else { return }
        guard isTextInput, let caretRect else {
            currentCaretRect = nil
            currentToken = token
            currentRangeLocation = rangeLocation
            hidePanel()
            return
        }
        // Blocklisted apps never show the pill (e.g. password managers).
        if let token, Self.isBundleBlocked(bundleID(for: token.pid), blocked: blockedBundleIDs()) {
            currentCaretRect = nil
            currentToken = token
            currentRangeLocation = rangeLocation
            hidePanel()
            return
        }
        // While visible, follow focus changes only within the same element
        // (caret/range updates); an element change hides the pill unless the
        // new element is click-qualified (first-show gate below).
        if panel.isVisible, let shownToken, let token, shownToken != token {
            hidePanel()
        }
        currentCaretRect = caretRect
        currentToken = token
        currentRangeLocation = rangeLocation
        if isdismissed(token: token, rangeLocation: rangeLocation, caretRect: caretRect) {
            // Dismissed via Escape at this caret (within tolerance); stay
            // hidden until the element or caret meaningfully changes.
            if panel.isVisible { hidePanel() }
            return
        }
        dismissedKey = nil
        escDismissedToken = nil
        if !panel.isVisible {
            // First show is per-element gated: it requires a live click
            // ticket whose hit-tested element is the currently focused
            // element (`clickQualified` from the observer; on the refresh
            // path the hit element itself is the qualifying element).
            guard clickQualified, token != nil,
                  let ticket = currentClickTicket, ticket.pid == token?.pid,
                  let t = lastClickUptime, DispatchTime.now() <= t + .milliseconds(1500)
            else { return }
        }
        let visibleFrame = screen(containing: caretRect)?.visibleFrame ?? NSScreen.main?.visibleFrame
        guard let visibleFrame else {
            hidePanel()
            return
        }
        if let pinnedOrigin {
            let pinnedVisibleFrame = screen(containing: CGRect(origin: pinnedOrigin, size: .zero))?.visibleFrame ?? visibleFrame
            panel.show(at: CaretPlacement.clampedOrigin(
                pinnedOrigin,
                size: TextFieldPillPanel.pillSize,
                visibleFrame: pinnedVisibleFrame
            ))
            shownToken = token
            return
        }
        let origin = CaretPlacement.pillOrigin(
            caretRect: caretRect,
            pillSize: TextFieldPillPanel.pillSize,
            visibleFrame: visibleFrame
        )
        panel.show(at: origin)
        shownToken = token
    }

    private func isdismissed(token: TextFieldFocusObserver.FocusToken?, rangeLocation: Int?, caretRect: CGRect) -> Bool {
        guard let dismissedKey else { return false }
        // Both tokens present and different -> not this element's dismissal.
        // (A missing token on either side falls back to rect tolerance.)
        if let token, let dismissedToken = dismissedKey.token, token != dismissedToken {
            return false
        }
        if let rangeLocation, let dismissedLocation = dismissedKey.rangeLocation,
           abs(rangeLocation - dismissedLocation) <= 2
        {
            return true
        }
        guard let dismissedRect = dismissedKey.caretRect else { return false }
        return abs(caretRect.origin.x - dismissedRect.origin.x) <= 4
            && abs(caretRect.origin.y - dismissedRect.origin.y) <= 4
    }

    private func handleMouseDown(ticket: TextFieldFocusObserver.ClickTicket) {
        guard isRunning else { return }
        if panel.isVisible, panel.frame.contains(ticket.point) { return }
        // Immutable ticket: supersedes any pending refresh from a prior click.
        currentClickTicket = ticket
        lastClickUptime = DispatchTime(uptimeNanoseconds: ticket.uptimeNanoseconds)
        dismissedKey = nil
        escDismissedToken = nil
        if panel.isVisible { hidePanel() }
        // Browsers post no AX notification when re-clicking into the already-
        // focused input at the same caret, so proactively re-query shortly
        // after the click (and again once focus has settled). Each retry
        // revalidates the ticket before evaluating.
        for delay in [0.12, 0.45] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.isRunning, self.currentClickTicket == ticket else { return }
                    self.focusObserver.refreshFocusedElementAfterClick(ticket: ticket)
                }
            }
        }
    }

    private func screen(containing rect: CGRect) -> NSScreen? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { $0.frame.contains(center) }
            ?? NSScreen.screens.first { $0.frame.intersects(rect) }
            ?? NSScreen.main
    }

    private func hidePanel() {
        panel.hide()
    }
}

private extension TextFieldPillController {
    // MARK: - Escape dismissal

    func installEscapeMonitors() {
        guard localKeyMonitor == nil, globalKeyMonitor == nil else { return }
        // Local covers events while TextZ itself is key (e.g. right after a
        // pill click); global covers keystrokes in the target app, which is
        // where the caret actually lives (its handler cannot consume events).
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                if Thread.isMainThread {
                    MainActor.assumeIsolated { self?.dismissForCurrentCaret() }
                } else {
                    Task { @MainActor [weak self] in self?.dismissForCurrentCaret() }
                }
            }
            return event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return } // Escape
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.dismissForCurrentCaret() }
            } else {
                Task { @MainActor [weak self] in self?.dismissForCurrentCaret() }
            }
        }
    }

    func removeEscapeMonitors() {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
            self.globalKeyMonitor = nil
        }
    }

    func dismissForCurrentCaret() {
        guard isRunning else { return }
        if panel.isVisible {
            // Esc#1: dismiss only when the pill was actually shown for the
            // current element+pid, and remember that element.
            guard let currentToken, shownToken == currentToken else {
                hidePanel()
                return
            }
            dismissedKey = DismissalKey(token: currentToken, rangeLocation: currentRangeLocation, caretRect: currentCaretRect)
            escDismissedToken = currentToken
            hidePanel()
            return
        } else if let escDismissedToken, escDismissedToken == currentToken,
                  shownToken == escDismissedToken, pinnedOrigin != nil
        {
            // Esc#2: forget the pin ONLY when Esc#1 dismissed this same
            // element (and it was shown for it). Esc pressed for other
            // purposes (closing menus) never reaches here because
            // `escDismissedToken` is nil then. Monitors stay session-wide.
            pinnedOrigin = nil
            UserDefaults.standard.removeObject(forKey: "pillPinnedOriginX")
            UserDefaults.standard.removeObject(forKey: "pillPinnedOriginY")
            DebugLog.write("[pill] pinned origin cleared")
            self.escDismissedToken = nil
        }
    }
}
