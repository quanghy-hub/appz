@testable import AppzFoundation
import Foundation
import os
import Testing

@Suite("AppzFoundation Tests")
struct AppzFoundationTests {
    @Test
    func appLogger() {
        let logger = AppLogger.make(category: "test", subsystem: "com.test.app")
        logger.info("Test log")
        #expect(type(of: logger) == Logger.self)
    }

    @Test
    func launchAtLoginErrorDescription() {
        let err = LaunchAtLoginError.registrationFailed("Domain error")
        #expect(err.localizedDescription.contains("Domain error"))
    }

    @Test
    func instanceGuardNeverStopsTestHost() async {
        #expect(AppInstanceGuard.isRunningTests)
        #expect(await AppInstanceGuard.shouldContinueLaunching(policy: .keepExisting))
        #expect(await AppInstanceGuard.shouldContinueLaunching(policy: .replaceExisting))
    }

    @Test
    func instanceGuardWaitStopsOnConditionOrTimeout() {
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
    func systemSettingsURLs() {
        #expect(SystemSettingsURLs.accessibility.absoluteString.contains("Privacy_Accessibility"))
        #expect(SystemSettingsURLs.screenCapture.absoluteString.contains("Privacy_ScreenCapture"))
        #expect(SystemSettingsURLs.inputMonitoring.absoluteString.contains("Privacy_ListenEvent"))
        #expect(SystemSettingsURLs.automation.absoluteString.contains("Privacy_Automation"))
        #expect(SystemSettingsURLs.keyboard.absoluteString.contains("Keyboard-Settings"))
    }
}
