import AppKit
import ApplicationServices
import AppzFoundation
import Foundation

extension TextFieldFocusObserver {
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

    func setFocusedElement(_ element: AXUIElement?) {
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

    func ticketIsRecent(_ ticket: ClickTicket) -> Bool {
        let ageNanoseconds = DispatchTime.now().uptimeNanoseconds &- ticket.uptimeNanoseconds
        return ageNanoseconds <= 1_500_000_000
    }
}
