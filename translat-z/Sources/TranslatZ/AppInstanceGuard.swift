import AppKit

enum AppInstanceGuard {
    static var hasExistingMainAppInstance: Bool {
        guard let bundleIdentifier = Bundle.main.bundleIdentifier else {
            return false
        }

        let currentProcessIdentifier = ProcessInfo.processInfo.processIdentifier
        let existingInstance = NSRunningApplication
            .runningApplications(withBundleIdentifier: bundleIdentifier)
            .first { $0.processIdentifier != currentProcessIdentifier && !$0.isTerminated }

        if #available(macOS 14.0, *) {
            existingInstance?.activate(options: [])
        } else {
            existingInstance?.activate(options: [.activateIgnoringOtherApps])
        }
        return existingInstance != nil
    }
}
