import TapMouseCore
import XCTest

@MainActor
final class SettingsViewModelTests: XCTestCase {
    final class FakeLaunchAtLoginController: LaunchAtLoginControlling {
        var shouldThrow = false
        var isEnabled = false

        func setEnabled(_ enabled: Bool) throws {
            if shouldThrow {
                throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed"])
            }
            isEnabled = enabled
        }
    }

    func testApplyLaunchAtLoginSuccessKeepsValue() {
        var config = AppConfig()
        config.general.launchAtLogin = false
        let fake = FakeLaunchAtLoginController()

        var caughtError: Error?
        applyLaunchAtLoginToggle(
            newValue: true,
            config: &config,
            controller: fake,
            onError: { caughtError = $0 }
        )

        XCTAssertTrue(config.general.launchAtLogin)
        XCTAssertTrue(fake.isEnabled)
        XCTAssertNil(caughtError)
    }

    func testApplyLaunchAtLoginFailureRevertsValue() {
        var config = AppConfig()
        config.general.launchAtLogin = false
        let fake = FakeLaunchAtLoginController()
        fake.shouldThrow = true

        var caughtError: Error?
        applyLaunchAtLoginToggle(
            newValue: true,
            config: &config,
            controller: fake,
            onError: { caughtError = $0 }
        )

        XCTAssertFalse(config.general.launchAtLogin, "Config should revert to false on failure")
        XCTAssertFalse(fake.isEnabled)
        XCTAssertNotNil(caughtError)
    }
}
