import AppKit

@main
struct TapMouseApp {
    @MainActor
    static func main() {
        if let bundleID = Bundle.main.bundleIdentifier {
            let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            for app in runningApps where app != NSRunningApplication.current {
                app.forceTerminate()
            }
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
