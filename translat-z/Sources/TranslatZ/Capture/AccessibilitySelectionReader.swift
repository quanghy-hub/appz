import AppKit
import ApplicationServices
import AppzPermissions

enum AccessibilitySelectionReader {
    static func captureSelectedText(requireSelectedRange: Bool = false) -> AccessibilityTextSelection? {
        guard MacPermissionType.accessibility.isGranted,
              let frontmostApp = NSWorkspace.shared.frontmostApplication
        else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(frontmostApp.processIdentifier)
        var focusedElementRef: CFTypeRef?
        let focusedStatus = AXUIElementCopyAttributeValue(
            appElement,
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

        let selectedRangeLength = selectedTextRangeLength(focusedElement)
        if requireSelectedRange, (selectedRangeLength ?? 0) <= 0 {
            return nil
        }

        var selectedValue: CFTypeRef?
        let selectedStatus = AXUIElementCopyAttributeValue(
            focusedElement,
            kAXSelectedTextAttribute as CFString,
            &selectedValue
        )

        guard selectedStatus == .success,
              let selectedText = selectedValue as? String,
              !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }

        return AccessibilityTextSelection(
            text: selectedText,
            processIdentifier: frontmostApp.processIdentifier,
            selectedRangeLength: selectedRangeLength
        )
    }

    private static func selectedTextRangeLength(_ element: AXUIElement) -> Int? {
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

        return selectedRange.length
    }
}
