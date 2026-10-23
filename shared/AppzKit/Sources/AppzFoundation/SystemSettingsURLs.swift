import Foundation
#if canImport(AppKit)
    import AppKit
#endif

public enum SystemSettingsURLs {
    public static let accessibility = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    public static let inputMonitoring = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
    public static let screenCapture = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
    public static let automation = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!
    public static let keyboard = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!

    @MainActor
    public static func open(_ url: URL) {
        #if canImport(AppKit)
            NSWorkspace.shared.open(url)
        #endif
    }
}
