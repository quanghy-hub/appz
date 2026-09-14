import AppKit
import CoreGraphics

public enum ScreenCapturePermission {
    public static func isGranted() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    public static func requestAccessIfNeeded() -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }
        // This will prompt the user if not yet determined; if denied, it returns false without prompting again
        let granted = CGRequestScreenCaptureAccess()
        // If still not granted, the user needs to enable in System Settings — caller should show guidance
        return granted
    }

    public static func openScreenRecordingSettings() {
        // Open System Settings → Privacy & Security → Screen Recording
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
