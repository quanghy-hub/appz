import AppKit
import AppzFoundation

@MainActor
@main
struct MainApp {
    static func main() async {
        guard AppInstanceGuard.shouldContinueLaunching() else { return }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
