import AppKit
import AppzFoundation

@MainActor
@main
struct MainApp {
    /// Giữ strong reference: `NSApplication.delegate` là weak, biến local có thể bị ARC thả trước `run()`.
    private static let delegate = AppDelegate()

    static func main() async {
        guard AppInstanceGuard.shouldContinueLaunching() else { return }

        let app = NSApplication.shared
        app.delegate = delegate
        app.run()
    }
}
