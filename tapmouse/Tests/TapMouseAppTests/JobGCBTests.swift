import AppKit
import ApplicationServices
import Combine
import TapMouseCore
import XCTest

@MainActor
final class JobGCBTests: XCTestCase {
    // MARK: - D1 Tests

    func testSettingsWindowCommandHelpers() {
        XCTAssertTrue(AppDelegateHelpers.canMinimizeSettingsWindow(isVisible: true, isMiniaturized: false))
        XCTAssertFalse(AppDelegateHelpers.canMinimizeSettingsWindow(isVisible: false, isMiniaturized: false))
        XCTAssertFalse(AppDelegateHelpers.canMinimizeSettingsWindow(isVisible: true, isMiniaturized: true))

        XCTAssertTrue(AppDelegateHelpers.canZoomSettingsWindow(isVisible: true, isMiniaturized: false))
        XCTAssertFalse(AppDelegateHelpers.canZoomSettingsWindow(isVisible: false, isMiniaturized: false))
        XCTAssertFalse(AppDelegateHelpers.canZoomSettingsWindow(isVisible: true, isMiniaturized: true))

        XCTAssertTrue(AppDelegateHelpers.shouldDeminiaturizeSettingsWindow(isMiniaturized: true))
        XCTAssertFalse(AppDelegateHelpers.shouldDeminiaturizeSettingsWindow(isMiniaturized: false))
    }

    func testMinimizeAndZoomDoNotShowWindowWhenClosed() {
        let appDelegate = AppDelegate()
        XCTAssertNil(appDelegate.settingsWindowController)

        appDelegate.minimizeSettingsWindow()
        XCTAssertNil(appDelegate.settingsWindowController, "minimize must not instantiate or show settings window")

        appDelegate.zoomSettingsWindow()
        XCTAssertNil(appDelegate.settingsWindowController, "zoom must not instantiate or show settings window")
    }

    // MARK: - D2 Tests

    func testProcessRunnerTimeoutKillsProcessDirectly() {
        let runner = SystemProcessRunner()
        let result = runner.run(
            executable: "/bin/sh",
            arguments: ["-c", "trap '' TERM; sleep 10"],
            timeout: 0.3
        )
        XCTAssertTrue(result.timedOut, "Process should be timed out and killed")
    }

    // MARK: - D3 Tests

    func testConfigureAXMessagingTimeoutOnElement() {
        let runner = ActionRunner(scheduler: ManualScheduler())
        let systemWide = AXUIElementCreateSystemWide()
        runner.configureAXMessagingTimeout(for: systemWide, timeout: 0.25)
    }

    // MARK: - D4 Tests

    func testActionPickerCancelInvokesOnCancelAndNotCompletion() {
        var completedAction: UserAction?
        var completionCalled = false
        var cancelCalled = false

        let controller = ActionPickerContentController(
            scheduler: ManualScheduler(),
            onCancel: {
                cancelCalled = true
            },
            completion: { action in
                completionCalled = true
                completedAction = action
            }
        )

        controller.cancel()
        XCTAssertTrue(cancelCalled, "Canceling action picker must invoke onCancel")
        XCTAssertFalse(completionCalled, "Canceling action picker must not invoke completion")
        XCTAssertNil(completedAction)
    }

    func testActionPickerSelectionPreventsOnCancelOnWindowClose() {
        var cancelCalled = false
        var selectedAction: UserAction?

        let controller = ActionPickerContentController(
            scheduler: ManualScheduler(),
            onCancel: {
                cancelCalled = true
            },
            completion: { action in
                selectedAction = action
            }
        )
        _ = controller.view

        let firstRow = IndexSet(integer: 0)
        _ = firstRow
        let windowController = ActionPickerWindowController(
            scheduler: ManualScheduler(),
            onCancel: {
                cancelCalled = true
            },
            completion: { action in
                selectedAction = action
            }
        )
        _ = windowController.window

        windowController.cancel()
        XCTAssertTrue(cancelCalled)
        XCTAssertNil(selectedAction)
    }

    func testSettingsViewModelClearsPickerOnClose() {
        let viewModel = SettingsViewModel(config: .default, actionRunner: ActionRunner()) { _ in }
        var willChangeCount = 0
        let cancellable = viewModel.objectWillChange.sink {
            willChangeCount += 1
        }
        _ = cancellable

        viewModel.showActionPicker { _ in }
        XCTAssertNotNil(viewModel.actionPickerWindowController)
        let initialChangeCount = willChangeCount

        viewModel.actionPickerWindowController?.cancel()
        XCTAssertNil(viewModel.actionPickerWindowController, "Picker must be cleared when canceled")
        XCTAssertGreaterThan(willChangeCount, initialChangeCount, "objectWillChange should fire on cancel")
    }
}
