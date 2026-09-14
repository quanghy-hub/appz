import Testing
import Foundation
@testable import AppzFoundation

@Suite("AppzFoundation Tests")
struct AppzFoundationTests {
    @Test
    func testAppLogger() {
        let logger = AppLogger.make(category: "test", subsystem: "com.test.app")
        logger.info("Test log")
        #expect(true)
    }

    @Test
    func testLaunchAtLoginErrorDescription() {
        let err = LaunchAtLoginError.registrationFailed("Domain error")
        #expect(err.localizedDescription.contains("Domain error"))
    }

    @Test
    func testSystemSettingsURLs() {
        #expect(SystemSettingsURLs.accessibility.absoluteString.contains("Privacy_Accessibility"))
        #expect(SystemSettingsURLs.screenCapture.absoluteString.contains("Privacy_ScreenCapture"))
        #expect(SystemSettingsURLs.inputMonitoring.absoluteString.contains("Privacy_ListenEvent"))
        #expect(SystemSettingsURLs.automation.absoluteString.contains("Privacy_Automation"))
    }
}
