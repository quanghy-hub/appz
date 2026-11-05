import Foundation

enum RuntimeEnvironment {
    /// True when the code runs inside an XCTest / Swift Testing bundle. Production code that would touch real user
    /// state (defaults, login items, other apps) must use an injected stand-in when this is true.
    static var isRunningUnderXCTest: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil
    }
}
