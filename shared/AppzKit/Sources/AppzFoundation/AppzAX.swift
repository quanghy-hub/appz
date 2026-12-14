import ApplicationServices
import Foundation

/// Shared Accessibility staging/query helpers for Chromium/Electron targets
/// whose AX tree does not materialize until signalled.
public enum AppzAX {
    /// Short messaging timeout so AX calls against a cold/busy target
    /// fail fast instead of stalling the caller.
    public static func applyMessagingTimeout(_ element: AXUIElement, seconds: TimeInterval = 0.25) {
        _ = AXUIElementSetMessagingTimeout(element, Float(seconds))
    }

    /// Stages `AXEnhancedUserInterface=true` on the application element for
    /// `pid` so Chromium/Electron builds its AX tree. Per-pid dedup stays at
    /// the call site; this only performs the single staging attempt.
    @discardableResult
    public static func stageEnhancedUI(pid: pid_t) -> AXError {
        let app = AXUIElementCreateApplication(pid)
        applyMessagingTimeout(app)
        return AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    }

    /// System-wide focused element, with the short messaging timeout applied
    /// to both the system-wide element and the returned element.
    public static func systemWideFocusedElement(timeout: TimeInterval = 0.25) -> AXUIElement? {
        let systemWide = AXUIElementCreateSystemWide()
        applyMessagingTimeout(systemWide, seconds: timeout)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        // Type-checked above via CFGetTypeID; `as?` would be a no-op downcast.
        let element = unsafeBitCast(value, to: AXUIElement.self)
        applyMessagingTimeout(element, seconds: timeout)
        return element
    }
}
