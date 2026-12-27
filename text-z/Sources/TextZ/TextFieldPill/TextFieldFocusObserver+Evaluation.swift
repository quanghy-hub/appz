import AppKit
import ApplicationServices
import AppzFoundation
import Foundation

extension TextFieldFocusObserver {
    // MARK: - Evaluation

    func isTextInputElement(_ element: AXUIElement) -> Bool {
        let role = stringAttribute(kAXRoleAttribute as CFString, of: element) ?? ""
        let subrole = stringAttribute(kAXSubroleAttribute as CFString, of: element)
        return TextInputClassifier.isTextInput(
            role: role,
            subrole: subrole,
            hasSettableValue: isSettable(kAXValueAttribute as CFString, of: element),
            hasSettableSelectedTextRange: isSettable(kAXSelectedTextRangeAttribute as CFString, of: element)
        )
    }

    func isEditableRole(_ element: AXUIElement) -> Bool {
        guard let role = role(of: element) else { return false }
        return ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role)
    }

    private func clickInsideElementFrame(_ element: AXUIElement, metrics: CaretPlacement.ScreenMetrics) -> Bool? {
        guard let clickPoint = mouseAnchor?.point,
              let primaryHeight = metrics.primaryHeight, let raw = axElementBounds(of: element),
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
        if let frontmostPid, frontmostPid != ProcessInfo.processInfo.processIdentifier {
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
        let candidates = gatherClickCandidates(hit: hit, systemW: systemW, frontmostPid: frontmostPid)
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

    private func gatherClickCandidates(
        hit: ClickHitResult,
        systemW: AXUIElement?,
        frontmostPid: pid_t?
    ) -> [(element: AXUIElement, source: String)] {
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
        var candidates: [(element: AXUIElement, source: String)] = []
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
        if let known = focusedElement {
            candidates.append((element: known, source: "known"))
        }
        return candidates
    }

    func evaluateFocusedElement() {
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

    func evaluate(_ element: AXUIElement) {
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
        deliver(
            isTextInput: true,
            caretRect: caretRect(of: element, metrics: metrics, range: range),
            token: elementToken,
            rangeLocation: range.map { Int($0.location) },
            clickQualified: qualified
        )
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
            return caretRectWithoutRange(of: element, metrics: metrics)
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
        // Retina pixel-coordinate variant of candidate 1. Gated in SCALED space: when the
        // app reports the caret in pixels but the frame in points, the raw rect fails
        // centerOK while its inverse-scaled form lands inside the frame; when both are in
        // points the scaled form falls outside and is correctly skipped.
        if let rawEmptyRange, needsInverseScale,
           centerOK(CaretPlacement.scaled(rawEmptyRange, by: 1 / scale))
        {
            candidates.append(convertInverseScaled(rawEmptyRange))
        }
        // Fallback anchor: the element's own frame.
        let elementBounds = rawFrame
        candidates.append(convert(elementBounds))
        if let elementBounds, needsInverseScale,
           centerOK(CaretPlacement.scaled(elementBounds, by: 1 / scale))
        {
            candidates.append(convertInverseScaled(elementBounds))
        }
        candidates.append(validMouseAnchorRect())

        let chosen = CaretPlacement.firstUsable(
            candidates,
            screenFrames: metrics.frames
        )
        if let chosen { renewMouseAnchorUseIfChosen(chosen) }
        DebugLog.writePill(
            "[pill] range=(\(range.location),\(range.length)) "
                + "ax=\(rawEmptyRange.map { NSStringFromRect($0) } ?? "nil") "
                + "ax1=\(rawLen1.map { NSStringFromRect($0) } ?? "nil") "
                + "elem=\(elementBounds.map { NSStringFromRect($0) } ?? "nil") "
                + "chosen=\(chosen.map { NSStringFromRect($0) } ?? "nil")"
        )
        return chosen
    }

    private func caretRectWithoutRange(of element: AXUIElement, metrics: CaretPlacement.ScreenMetrics) -> CGRect? {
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
        // Same scaled-space gate as the range path: only keep the inverse-scaled
        // variant when it (not the raw rect) centers inside the element frame.
        if scale != 1, scale > 0, let elementBounds,
           centerOK(CaretPlacement.scaled(elementBounds, by: 1 / scale))
        {
            candidates.append(convertRaw(CaretPlacement.scaled(elementBounds, by: 1 / scale)))
        }
        candidates.append(validMouseAnchorRect())
        let chosen = CaretPlacement.firstUsable(candidates, screenFrames: metrics.frames)
        if let chosen { renewMouseAnchorUseIfChosen(chosen) }
        DebugLog.writePill(
            "[pill] range=(nil) ax=nil elem=\(elementBounds.map { NSStringFromRect($0) } ?? "nil") chosen=\(chosen.map { NSStringFromRect($0) } ?? "nil")"
        )
        return chosen
    }

    // Element's AX role string (`kAXRoleAttribute`), if readable.
}
