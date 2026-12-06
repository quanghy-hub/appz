import AppKit
import AppzFoundation
import Foundation

// MARK: - System Settings

/// Opens System Settings. Injected in tests so no real System Settings app is ever launched.
@MainActor
protocol SystemSettingsOpening {
    func open(_ url: URL)
}

@MainActor
struct LiveSystemSettingsOpener: SystemSettingsOpening {
    typealias OpenURL = @MainActor (URL) -> Void

    private let isRunningTests: () -> Bool
    private let openURL: OpenURL

    init(
        isRunningTests: @escaping () -> Bool = { AppInstanceGuard.isRunningTests },
        openURL: @escaping OpenURL = { url in
            _ = NSWorkspace.shared.open(url)
        }
    ) {
        self.isRunningTests = isRunningTests
        self.openURL = openURL
    }

    func open(_ url: URL) {
        // Defense in depth: even if a live opener leaks into a test, never launch System Settings.
        guard !isRunningTests() else { return }
        openURL(url)
    }
}
