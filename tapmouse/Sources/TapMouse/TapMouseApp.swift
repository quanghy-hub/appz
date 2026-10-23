import AppKit
import AppzFoundation

@main
struct TapMouseApp {
    @MainActor
    static func main() {
        guard AppInstanceGuard.shouldContinueLaunching(policy: .replaceExisting) else { return }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
