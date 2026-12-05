import AppKit
import Combine
import TapMouseCore
import XCTest

/// Regression tests for the settings UI fixes:
/// - tuning ranges must be derived from (and stay tight against) the TapMouseCore clamps;
/// - config edits must go through one coalesced write path;
/// - the settings content size must match the window minimum size;
/// - the number field must never swallow or rewrite intermediate text.
@MainActor
final class SettingsUIRegressionTests: XCTestCase {
    // MARK: - Tuning ranges vs Core clamps

    private func assertRangeIsCoreClamp(
        _ name: String,
        _ range: ClosedRange<Int>,
        clamp: (Int) -> Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(
            clamp(range.lowerBound),
            range.lowerBound,
            "\(name): UI lower bound \(range.lowerBound) is not what the Core clamp accepts",
            file: file,
            line: line
        )
        XCTAssertEqual(
            clamp(range.upperBound),
            range.upperBound,
            "\(name): UI upper bound \(range.upperBound) is not what the Core clamp accepts",
            file: file,
            line: line
        )
        // One step outside each bound must clamp straight back to the bound: proves the UI range is
        // neither looser nor tighter than what the Core actually accepts.
        XCTAssertEqual(
            clamp(range.lowerBound - 1),
            range.lowerBound,
            "\(name): UI lower bound \(range.lowerBound) differs from the Core clamp minimum",
            file: file,
            line: line
        )
        XCTAssertEqual(
            clamp(range.upperBound + 1),
            range.upperBound,
            "\(name): UI upper bound \(range.upperBound) differs from the Core clamp maximum",
            file: file,
            line: line
        )
    }

    func testMouseTuningRangesMatchCoreClamps() {
        assertRangeIsCoreClamp("tapActionDelayMS", TuningRange.tapActionDelayMS) {
            HoldComboTiming(tapActionDelayMS: $0).tapActionDelayMS
        }
        assertRangeIsCoreClamp("doubleClickWindowMS", TuningRange.doubleClickWindowMS) {
            ButtonActionTiming(doubleClickWindowMS: $0).doubleClickWindowMS
        }
        assertRangeIsCoreClamp("minimumDoubleClickIntervalMS", TuningRange.minimumDoubleClickIntervalMS(doubleClickWindowMS: 400)) {
            ButtonActionTiming(doubleClickWindowMS: 400, minimumDoubleClickIntervalMS: $0).minimumDoubleClickIntervalMS
        }
        assertRangeIsCoreClamp("scrollLineCount", TuningRange.scrollLineCount) {
            MouseScrollSettings.clampedLineCount($0)
        }
        assertRangeIsCoreClamp("scrollPixelCount", TuningRange.scrollPixelCount) {
            MouseScrollSettings.clampedPixelCount($0)
        }
        assertRangeIsCoreClamp("horizontalActionPixels", TuningRange.scrollPixelCount) {
            MouseScrollSettings(horizontalActionPixels: $0).horizontalActionPixels
        }
    }

    func testTrackpadTuningRangesMatchCoreClamps() {
        assertRangeIsCoreClamp("rawSwipeDistancePermille", TuningRange.rawSwipeDistancePermille) {
            TrackpadTuningSettings(rawSwipeDistancePermille: $0).rawSwipeDistancePermille
        }
        assertRangeIsCoreClamp("rawSwipeOneShotWindowMS", TuningRange.rawSwipeOneShotWindowMS) {
            TrackpadTuningSettings(rawSwipeOneShotWindowMS: $0).rawSwipeOneShotWindowMS
        }
        assertRangeIsCoreClamp("touchEndDebounceMS", TuningRange.touchEndDebounceMS) {
            TrackpadTuningSettings(touchEndDebounceMS: $0).touchEndDebounceMS
        }
        assertRangeIsCoreClamp("tapMovementThresholdPermille", TuningRange.tapMovementThresholdPermille) {
            TrackpadTuningSettings(tapMovementThresholdPermille: $0).tapMovementThresholdPermille
        }
    }

    func testMinimumDoubleClickIntervalRangeFollowsWindow() {
        let wide = TuningRange.minimumDoubleClickIntervalMS(doubleClickWindowMS: 800)
        let narrow = TuningRange.minimumDoubleClickIntervalMS(doubleClickWindowMS: 200)
        XCTAssertGreaterThan(wide.upperBound, narrow.upperBound)
        XCTAssertEqual(
            narrow.upperBound,
            ButtonActionTiming(doubleClickWindowMS: 200, minimumDoubleClickIntervalMS: 10000).minimumDoubleClickIntervalMS
        )
    }

    func testEveryNamedTuningRangeContainsItsDefaultAndIsNonEmpty() {
        for entry in TuningRange.namedRanges {
            XCTAssertFalse(entry.range.isEmpty, "\(entry.name): empty range would trap the stepper")
            XCTAssertTrue(
                entry.range.contains(entry.defaultValue),
                "\(entry.name): default \(entry.defaultValue) must be inside \(entry.range) or the field would re-clamp it"
            )
        }
    }

    // MARK: - Number field text handling

    func testInvalidTextFieldTextDoesNotClobberTheModel() {
        let range = 20 ... 160
        XCTAssertNil(parseDebouncedInt(text: ""))
        XCTAssertNil(parseDebouncedInt(text: "abc"))
        XCTAssertNil(parseDebouncedInt(text: String(repeating: "9", count: 40)), "Overflowing digits must not trap")
        XCTAssertEqual(debouncedIntCommit(text: "abc", range: range, current: 55), .invalid)
        XCTAssertEqual(debouncedIntCommit(text: "", range: range, current: 55), .invalid)
        XCTAssertEqual(debouncedIntCommit(text: "55", range: range, current: 55), .unchanged)
        XCTAssertEqual(debouncedIntCommit(text: "5", range: range, current: 55), .value(20))
        XCTAssertEqual(debouncedIntCommit(text: "500", range: range, current: 55), .value(160))
    }

    // MARK: - Config write path

    private func makeViewModel(
        config: AppConfig = AppConfig(),
        flushDelay: Duration = .milliseconds(30),
        onChange: @escaping (AppConfig) -> Void = { _ in }
    ) -> SettingsViewModel {
        SettingsViewModel(
            config: config,
            actionRunner: ActionRunner(scheduler: ManualScheduler()),
            configFlushDelay: flushDelay,
            onChange: onChange
        )
    }

    func testConfigEditsAreCoalescedIntoOneWrite() {
        var writes: [AppConfig] = []
        let viewModel = makeViewModel { writes.append($0) }

        for value in [300, 320, 340, 360] {
            viewModel.mutateConfig { $0.holdCombo.timing.setTapActionDelayMS(value) }
        }

        XCTAssertTrue(viewModel.hasPendingConfigFlush)
        XCTAssertTrue(writes.isEmpty, "Edits must not hit the persistence path synchronously")

        XCTAssertTrue(waitUntil { writes.count == 1 }, "Coalesced flush never ran")
        XCTAssertEqual(writes.first?.holdCombo.timing.tapActionDelayMS, 360, "Flush must persist the latest value")
    }

    func testFlushPendingConfigEmitsImmediately() {
        var writes: [AppConfig] = []
        let viewModel = makeViewModel(flushDelay: .seconds(30)) { writes.append($0) }

        viewModel.mutateConfig { $0.mouseScroll.invertWheelDirection = true }
        XCTAssertTrue(writes.isEmpty)

        viewModel.flushPendingConfig()
        XCTAssertEqual(writes.count, 1)
        XCTAssertEqual(writes.first?.mouseScroll.invertWheelDirection, true)
        XCTAssertFalse(viewModel.hasPendingConfigFlush)
    }

    func testSetCaptureModeNotifiesAndPersistsThroughCoalescedPath() {
        var writes: [AppConfig] = []
        let viewModel = makeViewModel { writes.append($0) }

        var published = 0
        let cancellable = viewModel.objectWillChange.sink { published += 1 }
        defer { cancellable.cancel() }

        viewModel.setCaptureMode(.privateRawTouch)

        XCTAssertEqual(viewModel.config.trackpad.captureMode, .privateRawTouch)
        XCTAssertGreaterThan(published, 0, "Changing the capture mode must publish to SwiftUI")
        XCTAssertTrue(viewModel.hasPendingConfigFlush)

        XCTAssertTrue(waitUntil { writes.count == 1 })
        XCTAssertEqual(writes.first?.trackpad.captureMode, .privateRawTouch)
    }

    func testSetCaptureModeNormalizesUnsupportedModeLikeCore() {
        let viewModel = makeViewModel()
        viewModel.setCaptureMode(.publicListener)
        XCTAssertEqual(
            viewModel.config.trackpad.captureMode,
            TrackpadSettings(captureMode: .publicListener).captureMode,
            "The UI must persist exactly what the Core accepts for the requested mode"
        )
    }

    // MARK: - Capture mode control (no dead single-option Picker)

    func testCaptureModeControlIsReadOnlyLabelWhenRuntimeSupportsOneMode() {
        XCTAssertEqual(TrackpadCaptureMode.allCases.count, 1, "Runtime currently supports exactly one capture mode")

        let presentation = TrackpadCaptureModePresentation(selectedMode: .privateRawTouch)

        XCTAssertFalse(presentation.showsPicker, "A Picker with one option is dead UI and must not be rendered")
        XCTAssertEqual(presentation.pickerOptions, TrackpadCaptureMode.allCases)
        XCTAssertEqual(presentation.readOnlyValue, TrackpadCaptureMode.privateRawTouch.displayName)
        XCTAssertFalse(presentation.readOnlyLabel.isEmpty)
        XCTAssertEqual(presentation.accessibilityIdentifier, "trackpad-capture-mode-label")
    }

    func testCaptureModeControlRendersPickerWhenRuntimeSupportsMultipleModes() {
        let presentation = TrackpadCaptureModePresentation(
            selectedMode: .privateRawTouch,
            supportedModes: [.privateRawTouch, .publicListener]
        )

        XCTAssertTrue(presentation.showsPicker)
        XCTAssertEqual(presentation.pickerOptions, [.privateRawTouch, .publicListener])
        XCTAssertEqual(presentation.accessibilityIdentifier, "trackpad-capture-mode-picker")
    }

    func testCaptureModeReadOnlyLabelNeverClaimsAnUnsupportedMode() {
        let presentation = TrackpadCaptureModePresentation(selectedMode: .publicListener, supportedModes: [.privateRawTouch])

        XCTAssertFalse(presentation.showsPicker)
        XCTAssertEqual(presentation.selectedMode, .privateRawTouch)
        XCTAssertEqual(presentation.readOnlyValue, TrackpadCaptureMode.privateRawTouch.displayName)
    }

    // MARK: - Gesture toggles share one implementation

    func testBothGestureToggleEntryPointsReportCaptureModeError() {
        let gesture = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: .edgeSwipeRight)

        for useEdgeEntryPoint in [true, false] {
            var messages: [String] = []
            let viewModel = makeViewModel()
            viewModel.inlineErrorHandler = { messages.append($0) }
            let configBefore = viewModel.config

            if useEdgeEntryPoint {
                handleEdgeGestureToggle(gesture: gesture, shouldEnable: true, canRun: false, viewModel: viewModel)
            } else {
                handleTrackpadGestureToggle(gesture: gesture, shouldEnable: true, canRun: false, viewModel: viewModel)
            }

            XCTAssertEqual(messages.count, 1, "Entry point \(useEdgeEntryPoint) must report the capture-mode error")
            XCTAssertEqual(viewModel.config, configBefore, "A gesture that cannot run must not be persisted")
        }
    }

    func testBothGestureToggleEntryPointsEnableRunnableGestures() {
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .tap)

        for useEdgeEntryPoint in [true, false] {
            let viewModel = makeViewModel()
            if useEdgeEntryPoint {
                handleEdgeGestureToggle(gesture: gesture, shouldEnable: true, canRun: true, viewModel: viewModel)
            } else {
                handleTrackpadGestureToggle(gesture: gesture, shouldEnable: true, canRun: true, viewModel: viewModel)
            }

            XCTAssertEqual(
                viewModel.config.trackpad.mapping(for: gesture)?.enabled,
                true,
                "Entry point \(useEdgeEntryPoint) must enable a runnable gesture that has an executable action"
            )
        }
    }

    // MARK: - Window/content sizing

    /// Regression: the SwiftUI root must not demand more height than the window's *content* area can
    /// provide at its minimum frame size. A non-zero root minimum made NSHostingView clip the header,
    /// which cut off the top of the section picker.
    func testSettingsRootFitsContentAreaAtMinimumWindowSize() {
        let controller = SettingsWindowController(
            config: .default,
            actionRunner: ActionRunner(),
            trackpadGestureController: nil,
            onChange: { _ in },
            onClose: {}
        )

        guard let window = controller.window else {
            XCTFail("SettingsWindowController should have a window")
            return
        }

        var minimumFrame = window.frame
        minimumFrame.size = window.minSize
        window.setFrame(minimumFrame, display: false)

        let contentHeight = window.contentLayoutRect.height
        XCTAssertLessThan(
            contentHeight,
            SettingsWindowLayout.contentMinimumSize.height,
            "Precondition: the frame minimum includes the titlebar, so the content area is shorter"
        )
        XCTAssertGreaterThanOrEqual(
            contentHeight,
            SettingsWindowLayout.rootMinimumHeight,
            "A root minimum taller than the smallest content area clips the header"
        )
    }

    /// Regression: the section picker must stay centered on the window. The header row spans the
    /// full width; a leading inset (e.g. the sidebar width) moves the picker's center by half of it.
    func testSettingsHeaderHasNoHorizontalInset() {
        XCTAssertEqual(
            SettingsWindowLayout.headerLeadingInset,
            0,
            "The header spans the full window width; any leading inset shifts the centered picker"
        )
    }

    func testSettingsContentSizeMatchesWindowMinimumSize() {
        let window = SettingsWindowController(
            config: .default,
            actionRunner: ActionRunner(),
            trackpadGestureController: nil,
            onChange: { _ in },
            onClose: {}
        )

        guard let settingsWindow = window.window else {
            XCTFail("SettingsWindowController should have a window")
            return
        }

        XCTAssertEqual(
            SettingsWindowLayout.contentMinimumSize.width,
            settingsWindow.minSize.width,
            "Root view must never demand less/more width than the window allows"
        )
        XCTAssertEqual(
            SettingsWindowLayout.contentMinimumSize.height,
            settingsWindow.minSize.height,
            "Root view must never demand less/more height than the window allows"
        )
        XCTAssertGreaterThanOrEqual(
            SettingsWindowLayout.contentIdealSize.width,
            SettingsWindowLayout.contentMinimumSize.width
        )
        XCTAssertGreaterThanOrEqual(
            SettingsWindowLayout.contentIdealSize.height,
            SettingsWindowLayout.contentMinimumSize.height
        )
    }
}
