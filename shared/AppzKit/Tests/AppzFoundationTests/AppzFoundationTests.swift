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
    func testInstanceGuardNeverStopsTestHost() async {
        #expect(AppInstanceGuard.isRunningTests)
        #expect(await AppInstanceGuard.shouldContinueLaunching(policy: .keepExisting))
        #expect(await AppInstanceGuard.shouldContinueLaunching(policy: .replaceExisting))
    }

    @Test
    func testInstanceGuardWaitStopsOnConditionOrTimeout() {
        var calls = 0
        let start = Date()
        #expect(AppInstanceGuard.wait(timeout: 2) {
            calls += 1
            return calls >= 3
        })
        #expect(Date().timeIntervalSince(start) < 1)

        let timeoutStart = Date()
        #expect(!AppInstanceGuard.wait(timeout: 0.2) { false })
        #expect(Date().timeIntervalSince(timeoutStart) >= 0.2)
    }

    @Test
    func testSystemSettingsURLs() {
        #expect(SystemSettingsURLs.accessibility.absoluteString.contains("Privacy_Accessibility"))
        #expect(SystemSettingsURLs.screenCapture.absoluteString.contains("Privacy_ScreenCapture"))
        #expect(SystemSettingsURLs.inputMonitoring.absoluteString.contains("Privacy_ListenEvent"))
        #expect(SystemSettingsURLs.automation.absoluteString.contains("Privacy_Automation"))
        #expect(SystemSettingsURLs.keyboard.absoluteString.contains("Keyboard-Settings"))
    }
}
