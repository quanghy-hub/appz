import AppKit
import ApplicationServices
import AppzPermissions

public protocol AccessibilityElementProtocol: AnyObject, Sendable {
    func setMessagingTimeout(_ timeout: Float) -> AXError
    func copyFocusedElement() -> (any AccessibilityElementProtocol)?
    func copySelectedText() -> String?
    func copySelectedRange() -> CFRange?
    func copyValue() -> String?
    func copySubrole() -> String?
    func copyRole() -> String?
}

public extension AccessibilityElementProtocol {
    func copySubrole() -> String? { nil }
    func copyRole() -> String? { nil }
}

public protocol AccessibilityClientProtocol: Sendable {
    func applicationElement(for processIdentifier: pid_t) -> (any AccessibilityElementProtocol)?
}

/// Typed access to raw CoreFoundation attribute values.
///
/// `AXUIElementCopyAttributeValue` hands back an untyped `CFTypeRef`; the helpers below check
/// `CFGetTypeID` first and then perform a checked cast, so a wrong-typed value yields `nil`
/// instead of trapping.
enum AccessibilityAttributeCasting {
    static func element(from value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return cast(value, to: AXUIElement.self)
    }

    static func value(from rawValue: CFTypeRef?) -> AXValue? {
        guard let rawValue, CFGetTypeID(rawValue) == AXValueGetTypeID() else { return nil }
        return cast(rawValue, to: AXValue.self)
    }

    /// Reinterprets an already type-checked `CFTypeRef`.
    ///
    /// Swift's `as?` on CoreFoundation types is a compile-time no-op downcast (the compiler
    /// rejects it as "will always succeed"), so the runtime guarantee comes from the
    /// `CFGetTypeID` check the callers perform before calling this helper.
    private static func cast<T: AnyObject>(_ value: CFTypeRef, to _: T.Type) -> T {
        unsafeBitCast(value, to: T.self)
    }

    static func range(from rawValue: CFTypeRef?) -> CFRange? {
        guard let axValue = value(from: rawValue), AXValueGetType(axValue) == .cfRange else { return nil }
        var selectedRange = CFRange()
        guard AXValueGetValue(axValue, .cfRange, &selectedRange) else { return nil }
        return selectedRange
    }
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
              let focusedElement = AccessibilityAttributeCasting.element(from: focusedElementRef)
        else {
            return nil
        }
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

        guard rangeStatus == .success else {
            return nil
        }
        return AccessibilityAttributeCasting.range(from: rangeValue)
    }

    func copySubrole() -> String? {
        var subroleRef: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            element,
            kAXSubroleAttribute as CFString,
            &subroleRef
        )
        guard status == .success else { return nil }
        return subroleRef as? String
    }

    func copyRole() -> String? {
        var roleRef: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            element,
            kAXRoleAttribute as CFString,
            &roleRef
        )
        guard status == .success else { return nil }
        return roleRef as? String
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

        // Secure fields must never be read (and the Cmd+C fallback must not run):
        // explicit secure subrole, or a plain text field whose subrole is unreadable.
        let subrole = focusedElement.copySubrole()
        let role = focusedElement.copyRole()
        let isSecureField = subrole == kAXSecureTextFieldSubrole as String
            || (role == kAXTextFieldRole as String && subrole == nil)
        if isSecureField {
            return AccessibilityTextSelection(
                text: "",
                processIdentifier: processIdentifier,
                selectedRangeLength: nil,
                isSecureField: true
            )
        }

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
            if range.location <= nsString.length, range.length <= nsString.length - range.location {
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
