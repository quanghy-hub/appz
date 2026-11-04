import Combine
import TapMouseCore
import XCTest

@MainActor
final class SettingsTrackpadToggleTests: XCTestCase {
    func testEdgeGestureToggleCannotRunNotifiesObjectWillChange() {
        let runner = ActionRunner(scheduler: ManualScheduler())
        let viewModel = SettingsViewModel(config: AppConfig(), actionRunner: runner) { _ in }
        viewModel.inlineErrorHandler = { _ in }

        let gesture = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: .edgeSwipeRight)

        var notified = false
        let cancellable = viewModel.objectWillChange.sink {
            notified = true
        }
        _ = cancellable

        handleEdgeGestureToggle(
            gesture: gesture,
            shouldEnable: true,
            canRun: false,
            viewModel: viewModel
        )

        XCTAssertTrue(notified, "Toggling edge gesture when !canRun must notify objectWillChange to reset the toggle")
    }

    func testEdgeGestureToggleActionPickerCancelledNotifiesObjectWillChange() {
        let runner = ActionRunner(scheduler: ManualScheduler())
        var config = AppConfig()
        let gesture = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: .edgeSwipeRight)
        config.trackpad.clearAction(for: gesture)

        let viewModel = SettingsViewModel(config: config, actionRunner: runner) { _ in }
        viewModel.actionPickerPresenter = { completion in
            // Simulate user cancelling or picking non-executable action
            completion(nil)
        }

        var notified = false
        let cancellable = viewModel.objectWillChange.sink {
            notified = true
        }
        _ = cancellable

        handleEdgeGestureToggle(
            gesture: gesture,
            shouldEnable: true,
            canRun: true,
            viewModel: viewModel
        )

        XCTAssertTrue(notified, "Cancelling action picker for edge gesture must notify objectWillChange to reset the toggle")
    }

    func testTrackpadGestureToggleActionPickerCancelledNotifiesObjectWillChange() {
        let runner = ActionRunner(scheduler: ManualScheduler())
        var config = AppConfig()
        let gesture = TrackpadGestureID(fingerCount: .two, kind: .tap)
        config.trackpad.clearAction(for: gesture)

        let viewModel = SettingsViewModel(config: config, actionRunner: runner) { _ in }
        viewModel.actionPickerPresenter = { completion in
            // Simulate user cancelling or picking non-executable action
            completion(nil)
        }

        var notified = false
        let cancellable = viewModel.objectWillChange.sink {
            notified = true
        }
        _ = cancellable

        handleTrackpadGestureToggle(
            gesture: gesture,
            shouldEnable: true,
            canRun: true,
            viewModel: viewModel
        )

        XCTAssertTrue(notified, "Cancelling action picker for trackpad gesture must notify objectWillChange to reset the toggle")
    }
}
