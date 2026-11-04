import AppKit
import TapMouseCore
import XCTest

@MainActor
final class RuntimeManagerTests: XCTestCase {
    func testSettingsViewModelReceivesNewTrackpadGestureControllerAfterResume() {
        var didSync = false
        var didRestore = false
        let runtime = RuntimeManager(
            preferenceGuardSync: { _ in didSync = true },
            preferenceGuardRestore: { didRestore = true }
        )
        runtime.startTrackpadGestures(config: .default)
        let initialController = runtime.trackpadGestureController
        XCTAssertNotNil(initialController)

        let viewModel = SettingsViewModel(
            config: .default,
            actionRunner: runtime.actionRunner,
            trackpadGestureController: runtime.trackpadGestureController,
            onChange: { _ in }
        )
        XCTAssertIdentical(viewModel.trackpadGestureController, initialController)

        runtime.pause()
        XCTAssertTrue(runtime.isPaused)
        XCTAssertNil(runtime.trackpadGestureController)
        XCTAssertTrue(didRestore)

        runtime.resume(config: .default)
        XCTAssertFalse(runtime.isPaused)
        let resumedController = runtime.trackpadGestureController
        XCTAssertNotNil(resumedController)
        XCTAssertFalse(resumedController === initialController)
        XCTAssertTrue(didSync)

        // ViewModel must reflect the new trackpadGestureController after resume,
        // rather than staying stale or nil (which causes "Trackpad runtime not started" in UI).
        XCTAssertIdentical(viewModel.trackpadGestureController, resumedController)
    }

    func testSettingsViewModelWithProviderClosureTracksRuntimeController() {
        let runtime = RuntimeManager(
            preferenceGuardSync: { _ in },
            preferenceGuardRestore: {}
        )
        runtime.startTrackpadGestures(config: .default)
        let initialController = runtime.trackpadGestureController

        let viewModel = SettingsViewModel(
            config: .default,
            actionRunner: runtime.actionRunner,
            trackpadGestureControllerProvider: runtime.trackpadGestureControllerProvider,
            onChange: { _ in }
        )
        XCTAssertIdentical(viewModel.trackpadGestureController, initialController)

        runtime.pause()
        XCTAssertNil(viewModel.trackpadGestureController)

        runtime.resume(config: .default)
        XCTAssertIdentical(viewModel.trackpadGestureController, runtime.trackpadGestureController)
    }

    func testPausedRuntimeDoesNotStartEventTapOrTrackpadGestures() {
        let runtime = RuntimeManager(
            preferenceGuardSync: { _ in },
            preferenceGuardRestore: {}
        )
        runtime.pause()
        XCTAssertTrue(runtime.isPaused)

        runtime.startEventTap(config: .default)
        runtime.startTrackpadGestures(config: .default)
        XCTAssertNil(runtime.trackpadGestureController)
    }

    func testApplyConfigPassesSettingsToTrackpadGestureController() {
        let runtime = RuntimeManager(
            preferenceGuardSync: { _ in },
            preferenceGuardRestore: {}
        )
        var initialConfig = AppConfig()
        initialConfig.trackpad.runtimeEnabled = true
        runtime.startTrackpadGestures(config: initialConfig)

        var newConfig = initialConfig
        newConfig.trackpad.runtimeEnabled = false
        runtime.applyConfig(newConfig)

        XCTAssertNotNil(runtime.trackpadGestureController)
    }
}
