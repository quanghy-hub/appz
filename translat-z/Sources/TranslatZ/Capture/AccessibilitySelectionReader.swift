import AppKit
import ApplicationServices
import AppzPermissions

public protocol AccessibilityElementProtocol: AnyObject, Sendable {
    func setMessagingTimeout(_ timeout: Float) -> AXError
    func copyFocusedElement() -> (any AccessibilityElementProtocol)?
    func copySelectedText() -> String?
    func copySelectedRange() -> CFRange?
    func copyValue() -> String?
}

public protocol AccessibilityClientProtocol: Sendable {
    func applicationElement(for processIdentifier: pid_t) -> (any AccessibilityElementProtocol)?
}

final class RealAccessibilityElement: AccessibilityElementProtocol, @unchecked Sendable {
    let element: AXUIElement

    init(element: AXUIElement) {
        self.element = element
    }

    func setMessagingTimeout(_ timeout: Float) -> AXError {
        AXUIElementSetMessagingTimeout(element, timeout)
    }

    func copyFocusedElement() -> (any AccessibilityElementProtocol)? {
        var focusedElementRef: CFTypeRef?
        let focusedStatus = AXUIElementCopyAttributeValue(
            element,
            kAXFocusedUIElementAttribute as CFString,
            &focusedElementRef
        )

        guard focusedStatus == .success,
              let focusedElementValue = focusedElementRef,
              CFGetTypeID(focusedElementValue) == AXUIElementGetTypeID()
        else {
            return nil
        }
        // swiftlint:disable:next force_cast
        let focusedElement = focusedElementValue as! AXUIElement
        return RealAccessibilityElement(element: focusedElement)
    }

    func copySelectedText() -> String? {
        var selectedValue: CFTypeRef?
        let selectedStatus = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextAttribute as CFString,
            &selectedValue
        )

        guard selectedStatus == .success,
              let selectedText = selectedValue as? String
        else {
            return nil
        }
        return selectedText
    }

    func copySelectedRange() -> CFRange? {
        var rangeValue: CFTypeRef?
        let rangeStatus = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            &rangeValue
        )

        guard rangeStatus == .success,
              let rangeValueRef = rangeValue
        else {
            return nil
        }
        // swiftlint:disable:next force_cast
        let axValue = rangeValueRef as! AXValue
        guard AXValueGetType(axValue) == .cfRange else {
            return nil
        }

        var selectedRange = CFRange()
        guard AXValueGetValue(axValue, .cfRange, &selectedRange) else {
            return nil
        }
        return selectedRange
    }

    func copyValue() -> String? {
        var valueRef: CFTypeRef?
        let valueStatus = AXUIElementCopyAttributeValue(
            element,
            kAXValueAttribute as CFString,
            &valueRef
        )
        guard valueStatus == .success,
              let text = valueRef as? String
        else {
            return nil
        }
        return text
    }
}

final class RealAccessibilityClient: AccessibilityClientProtocol, @unchecked Sendable {
    func applicationElement(for processIdentifier: pid_t) -> (any AccessibilityElementProtocol)? {
        let appElement = AXUIElementCreateApplication(processIdentifier)
        return RealAccessibilityElement(element: appElement)
    }
}

@MainActor
enum AccessibilitySelectionReader {
    static var client: any AccessibilityClientProtocol = RealAccessibilityClient()

    static func captureSelectedText(
        requireSelectedRange: Bool = false,
        isAccessibilityGranted: @autoclosure () -> Bool = MacPermissionType.accessibility.isGranted,
        processIdentifier: pid_t? = NSWorkspace.shared.frontmostApplication?.processIdentifier,
        client: any AccessibilityClientProtocol = client
    ) -> AccessibilityTextSelection? {
        guard isAccessibilityGranted(),
              let processIdentifier,
              let appElement = client.applicationElement(for: processIdentifier)
        else {
            return nil
        }
        _ = appElement.setMessagingTimeout(0.25)

        guard let focusedElement = appElement.copyFocusedElement() else {
            return nil
        }
        _ = focusedElement.setMessagingTimeout(0.25)

        let selectedRange = focusedElement.copySelectedRange()
        let selectedRangeLength = selectedRange?.length

        if requireSelectedRange, (selectedRangeLength ?? 0) <= 0 {
            return nil
        }

        var selectedText = focusedElement.copySelectedText()

        if selectedText == nil || selectedText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true,
           let range = selectedRange,
           range.length > 0,
           range.location >= 0,
           let fullText = focusedElement.copyValue()
        {
            let nsString = fullText as NSString
            if range.location + range.length <= nsString.length {
                selectedText = nsString.substring(with: NSRange(location: range.location, length: range.length))
            }
        }

        guard let selectedText,
              !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }

        return AccessibilityTextSelection(
            text: selectedText,
            processIdentifier: processIdentifier,
            selectedRangeLength: selectedRangeLength
        )
    }
}
