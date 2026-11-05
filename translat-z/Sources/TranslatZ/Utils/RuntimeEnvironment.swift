import AppKit

enum RuntimeEnvironment {
    /// True inside an XCTest run. Used only as a safety net so a test that forgets to inject a storage directory
    /// or a pasteboard can never touch the user's real clipboard history or clipboard.
    static let isRunningUnderXCTest: Bool = {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil || environment["XCTestBundlePath"] != nil
    }()
}

public extension NSPasteboard {
    /// The pasteboard the app reads and writes. Under XCTest this is a private named pasteboard.
    static var appGeneral: NSPasteboard {
        guard RuntimeEnvironment.isRunningUnderXCTest else { return .general }
        return NSPasteboard(name: NSPasteboard.Name("com.best.translatz.xctest.\(ProcessInfo.processInfo.processIdentifier)"))
    }
}
