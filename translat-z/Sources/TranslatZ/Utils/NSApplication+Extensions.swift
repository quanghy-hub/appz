import AppKit

public extension NSApplication {
    /// Safely activates the application across different macOS versions.
    func activateApp() {
        if #available(macOS 14.0, *) {
            activate()
        } else {
            activate(ignoringOtherApps: true)
        }
    }
}
