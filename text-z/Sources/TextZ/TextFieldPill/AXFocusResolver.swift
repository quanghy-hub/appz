import ApplicationServices
import AppzFoundation
import Foundation

/// Single resolution path for the system/app focused AX element, with the
/// shared short messaging timeout applied to every element touched. Used by
/// both `TextFieldFocusObserver` (pill) and `TextInserter` (dictation paste)
/// so focused-element queries cannot drift apart.
enum AXFocusResolver {
    static func applyTimeout(_ element: AXUIElement) {
        AppzAX.applyMessagingTimeout(element)
    }

    /// Focused element of `appElement` (or of a container such as a web
    /// area), with timeouts applied to both the queried and returned element.
    static func focusedElement(in appElement: AXUIElement) -> AXUIElement? {
        applyTimeout(appElement)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let element = AccessibilityAttributeCasting.element(from: value)
        else { return nil }
        applyTimeout(element)
        return element
    }

    static func focusedElement(of element: AXUIElement) -> AXUIElement? {
        focusedElement(in: element)
    }

    static func systemWideFocusedElement() -> AXUIElement? {
        AppzAX.systemWideFocusedElement()
    }
}
