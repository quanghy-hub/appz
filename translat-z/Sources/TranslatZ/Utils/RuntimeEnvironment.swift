import AppKit
import AppzClipboard

public enum RuntimeEnvironment {
    /// True inside an XCTest run. Used only as a safety net so a test that forgets to inject a storage directory,
    /// a pasteboard or a credential backend can never touch the user's real clipboard history, clipboard or Keychain.
    public static let isRunningUnderXCTest = ClipboardEnvironment.isRunningUnderXCTest

    /// Volatile `UserDefaults` suite for test runs so a test never reads or writes the user's real defaults.
    /// A single suite per test process keeps settings consistent across objects created in the same run.
    public nonisolated(unsafe) static let defaultUserDefaults: UserDefaults = {
        guard isRunningUnderXCTest else { return .standard }
        let suiteName = "com.best.translatz.xctest.\(ProcessInfo.processInfo.processIdentifier)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }()
}
