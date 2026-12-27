import AppKit
import ApplicationServices
import AppzFoundation
import Foundation

extension TextFieldFocusObserver {
    struct ClickHitResult {
        let element: AXUIElement?
        let hitRole: String?
        let sawWebArea: Bool
    }

    func role(of element: AXUIElement) -> String? {
        stringAttribute(kAXRoleAttribute as CFString, of: element)
    }

    /// System-wide focused element. Chromium populates this for in-page
    /// inputs even when the per-app query lags behind, once its AX tree
    /// exists. The result gets a short messaging timeout before any
    /// attribute reads on it.
    func systemFocusedElement() -> AXUIElement? {
        AXFocusResolver.systemWideFocusedElement()
    }

    /// For a web area, its focused descendant (the actual in-page input).
    func innerFocusedElement(of el: AXUIElement) -> AXUIElement? {
        guard role(of: el) == "AXWebArea" else { return nil }
        return copyFocusedElement(from: el)
    }

    /// Hit-test the last click position and walk up to a text input.
    /// `hitRole` is the deepest (hit) element's role; `sawWebArea` records
    /// whether the hit or any ancestor was a web area (a Chromium page).
    func textElementAtLastClick(metrics: CaretPlacement.ScreenMetrics) -> ClickHitResult {
        guard let clickPoint = mouseAnchor?.point, let primaryHeight = metrics.primaryHeight else {
            return ClickHitResult(element: nil, hitRole: nil, sawWebArea: false)
        }
        let systemWide = AXUIElementCreateSystemWide()
        AXFocusResolver.applyTimeout(systemWide)
        var hit: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(
            systemWide,
            Float(clickPoint.x),
            Float(primaryHeight - clickPoint.y),
            &hit
        )
        guard status == .success, let hit else {
            return ClickHitResult(element: nil, hitRole: nil, sawWebArea: false)
        }
        AXFocusResolver.applyTimeout(hit)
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
                return ClickHitResult(element: nil, hitRole: deepestHitRole, sawWebArea: sawWebArea)
            }
            // Hit-test acceptance requires a true editable role; container roles (AXGroup/AXWebArea/...) never qualify from hit-testing alone.
            if isEditableRole(current) {
                return ClickHitResult(element: current, hitRole: deepestHitRole, sawWebArea: sawWebArea)
            }
            var parentRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parentRef) == .success,
                  let parent = AccessibilityAttributeCasting.element(from: parentRef)
            else { break }
            current = parent
        }
        return ClickHitResult(element: nil, hitRole: deepestHitRole, sawWebArea: sawWebArea)
    }

    /// Real Chromium caret rect via the text-marker pair, in RAW AX
    /// top-left coordinates. `AXBoundsForRange` is garbage for web inputs,
    /// while `AXSelectedTextMarkerRange` + `AXBoundsForTextMarkerRange`
    /// returns the true caret bounds; a zero rect means no answer.
    func webMarkerBounds(of element: AXUIElement) -> CGRect? {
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
    func axBoundsForRange(_ range: CFRange, of element: AXUIElement) -> CGRect? {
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
    func axElementBounds(of element: AXUIElement) -> CGRect? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, axBoundsAttributeName as CFString, &value) == .success,
              let axValue = AccessibilityAttributeCasting.value(from: value),
              AXValueGetType(axValue) == .cgRect
        else { return nil }
        var bounds = CGRect.zero
        guard AXValueGetValue(axValue, .cgRect, &bounds) else { return nil }
        return bounds
    }

    func recordMouseDown() {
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
    func validMouseAnchorRect() -> CGRect? {
        guard let mouseAnchor else { return nil }
        let elapsedSinceUsed = TimeInterval(
            DispatchTime.now().uptimeNanoseconds &- mouseAnchor.lastUsedUptime.uptimeNanoseconds
        ) / 1_000_000_000
        guard elapsedSinceUsed <= 15 else { return nil }
        return CGRect(origin: mouseAnchor.point, size: CGSize(width: 0, height: 0))
    }

    func renewMouseAnchorUse() {
        mouseAnchor?.lastUsedUptime = DispatchTime.now()
    }

    func renewMouseAnchorUseIfChosen(_ chosen: CGRect) {
        guard let anchorRect = validMouseAnchorRect(), chosen == anchorRect else { return }
        renewMouseAnchorUse()
    }

    func deliver(isTextInput: Bool, caretRect: CGRect?, token: FocusToken?, rangeLocation: Int?, clickQualified: Bool) {
        guard isRunning else { return }
        onFocusChange?(isTextInput, caretRect, token, rangeLocation, clickQualified)
    }

    // MARK: - AX attribute helpers

    func stringAttribute(_ attribute: CFString, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? String
    }

    func isSettable(_ attribute: CFString, of element: AXUIElement) -> Bool {
        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(element, attribute, &settable) == .success else { return false }
        return settable.boolValue
    }

    func copyFocusedElement(from appElement: AXUIElement) -> AXUIElement? {
        AXFocusResolver.focusedElement(in: appElement)
    }

    func copySelectedRange(of element: AXUIElement) -> CFRange? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success
        else { return nil }
        return AccessibilityAttributeCasting.range(from: value)
    }
}
