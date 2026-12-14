import AppKit
import Foundation

public enum ClipboardEnvironment {
    /// True inside an XCTest run. Used as a safety net so a test that forgets to inject a pasteboard or a
    /// storage directory can never touch the user's real clipboard or clipboard history.
    public static let isRunningUnderXCTest: Bool = {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil || environment["XCTestBundlePath"] != nil
    }()
}

public extension NSPasteboard {
    /// The pasteboard the app reads and writes. Under XCTest this is a private named pasteboard.
    static var appGeneral: NSPasteboard {
        guard ClipboardEnvironment.isRunningUnderXCTest else { return .general }
        return NSPasteboard(
            name: NSPasteboard.Name("com.appz.clipboard.xctest.\(ProcessInfo.processInfo.processIdentifier)")
        )
    }
}
