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

    func testTrackpadGestureToggleDisabledWhenCannotRun() {
        XCTAssertFalse(resolvedTrackpadGestureToggleEnabled(shouldEnable: true, canRun: false))
        XCTAssertTrue(resolvedTrackpadGestureToggleEnabled(shouldEnable: true, canRun: true))
        XCTAssertFalse(resolvedTrackpadGestureToggleEnabled(shouldEnable: false, canRun: true))
    }

    func testTogglePrimaryModifierCancelledNotifiesObjectWillChange() {
        let runner = ActionRunner(scheduler: ManualScheduler())
        let viewModel = SettingsViewModel(config: AppConfig(), actionRunner: runner) { _ in }
        viewModel.riskyPrimaryButtonConfirmer = { _ in false }

        var notified = false
        let cancellable = viewModel.objectWillChange.sink {
            notified = true
        }
        _ = cancellable

        let result = viewModel.togglePrimaryModifier(button: .right, enabled: true)
        XCTAssertFalse(result)
        XCTAssertTrue(notified, "Cancelling risky primary button confirmation must notify objectWillChange")
    }

    func testShowActionPickerReusesExistingVisibleWindow() {
        let runner = ActionRunner(scheduler: ManualScheduler())
        let viewModel = SettingsViewModel(config: AppConfig(), actionRunner: runner) { _ in }

        var firstCompletionInvoked = false
        var secondCompletionInvoked = false

        viewModel.showActionPicker { _ in
            firstCompletionInvoked = true
        }
        let first = viewModel.actionPickerWindowController
        XCTAssertNotNil(first)
        first?.window?.setIsVisible(true)

        viewModel.showActionPicker { _ in
            secondCompletionInvoked = true
        }
        let second = viewModel.actionPickerWindowController
        XCTAssertNotNil(second)
        XCTAssertFalse(first === second, "Opening action picker while visible must present a new picker instead of reusing")
        XCTAssertFalse(first?.window?.isVisible ?? true, "Previously visible picker window must be closed")
        XCTAssertFalse(firstCompletionInvoked, "Closing the previous picker must not invoke its completion")

        second?.close()
    }

    func testPermissionManagerMonitoringLifecycle() {
        let manager = PermissionManager()
        manager.startMonitoring(interval: 5.0)
        XCTAssertTrue(manager.coordinator.isMonitoring)
        manager.stopMonitoring()
        XCTAssertFalse(manager.coordinator.isMonitoring)
    }
}
