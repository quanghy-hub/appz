import AppKit
import AppzUI
import TapMouseCore
import XCTest

@MainActor
final class AppDelegateHelpersTests: XCTestCase {
    func testNativePreferenceSignatureFourFingerTapDoesNotSuppressNativeDefault() {
        let fourFingerTap = TrackpadGestureID(fingerCount: .four, kind: .tap)
        var settings = TrackpadSettings.default
        settings.mappings = [
            TrackpadGestureMapping(
                gesture: fourFingerTap,
                enabled: true,
                action: .catalogAction(actionId: "spotlight")
            )
        ]

        let signature = AppDelegateHelpers.nativePreferenceSignature(for: settings)
        XCTAssertEqual(
            signature[fourFingerTap],
            false,
            "4-finger tap has no native default, so its signature entry must be false (does not suppress native default)"
        )
    }

    func testNativePreferenceSignatureHandlesDuplicateMappingsWithoutCrashing() {
        let threeFingerTap = TrackpadGestureID(fingerCount: .three, kind: .tap)
        var settings = TrackpadSettings.default
        settings.mappings = [
            TrackpadGestureMapping(
                gesture: threeFingerTap,
                enabled: false,
                action: nil
            ),
            TrackpadGestureMapping(
                gesture: threeFingerTap,
                enabled: true,
                action: .catalogAction(actionId: "mission-control")
            )
        ]

        let signature = AppDelegateHelpers.nativePreferenceSignature(for: settings)
        XCTAssertEqual(
            signature[threeFingerTap],
            true,
            "Duplicate gesture mappings should not crash and should resolve cleanly"
        )
    }

    func testSettingsWindowHasMinimumSizeSet() {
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

        let minimumSize = AppDelegateHelpers.defaultMinimumSettingsSize
        XCTAssertEqual(
            window.minSize,
            minimumSize,
            "Settings window must set the shared minimum size"
        )
        XCTAssertGreaterThanOrEqual(minimumSize.width, AppzPanelMetrics.standardSettingsWidth)
        XCTAssertGreaterThanOrEqual(minimumSize.height, AppzPanelMetrics.standardSettingsHeight)
    }

    func testResizedSettingsFrameDoesNotShrinkBelowMinimumSize() {
        let minimumSize = AppDelegateHelpers.defaultMinimumSettingsSize
        let initialFrame = NSRect(x: 200, y: 200, width: minimumSize.width, height: minimumSize.height)
        let screen = NSRect(x: 0, y: 0, width: 1920, height: 1080)

        var frame = initialFrame
        for _ in 0 ..< 10 {
            frame = AppDelegateHelpers.resizedSettingsFrame(
                current: frame,
                screen: screen,
                scale: 0.85
            )
        }

        XCTAssertEqual(frame.width, minimumSize.width)
        XCTAssertEqual(frame.height, minimumSize.height)
    }

    func testResizedSettingsFrameWithZeroMinimumSizeFallsBackToDefaultMinimum() {
        let minimumSize = AppDelegateHelpers.defaultMinimumSettingsSize
        let initialFrame = NSRect(x: 200, y: 200, width: minimumSize.width, height: minimumSize.height)
        let screen = NSRect(x: 0, y: 0, width: 1920, height: 1080)

        let frame = AppDelegateHelpers.resizedSettingsFrame(
            current: initialFrame,
            screen: screen,
            scale: 0.5,
            minimumSize: .zero
        )

        XCTAssertEqual(frame.width, minimumSize.width)
        XCTAssertEqual(frame.height, minimumSize.height)
    }

    func testShouldSyncNativePreferencesWhenRunningAndChangedReturnsTrue() {
        let threeFingerTap = TrackpadGestureID(fingerCount: .three, kind: .tap)
        var previous = TrackpadSettings.default
        previous.mappings = [
            TrackpadGestureMapping(gesture: threeFingerTap, enabled: false, action: nil)
        ]
        var new = TrackpadSettings.default
        new.mappings = [
            TrackpadGestureMapping(
                gesture: threeFingerTap,
                enabled: true,
                action: .catalogAction(actionId: "mission-control")
            )
        ]

        let shouldSync = AppDelegateHelpers.shouldSyncNativePreferences(
            previous: previous,
            new: new,
            isPaused: false
        )
        XCTAssertTrue(shouldSync, "Signature changed while running must trigger preference sync")
    }

    func testShouldSyncNativePreferencesWhenPausedReturnsFalseEvenIfChanged() {
        let threeFingerTap = TrackpadGestureID(fingerCount: .three, kind: .tap)
        var previous = TrackpadSettings.default
        previous.mappings = [
            TrackpadGestureMapping(gesture: threeFingerTap, enabled: false, action: nil)
        ]
        var new = TrackpadSettings.default
        new.mappings = [
            TrackpadGestureMapping(
                gesture: threeFingerTap,
                enabled: true,
                action: .catalogAction(actionId: "mission-control")
            )
        ]

        let shouldSync = AppDelegateHelpers.shouldSyncNativePreferences(
            previous: previous,
            new: new,
            isPaused: true
        )
        XCTAssertFalse(shouldSync, "Preference sync must be suppressed while paused to keep system defaults intact")
    }

    func testShouldSyncNativePreferencesWhenUnchangedReturnsFalse() {
        let threeFingerTap = TrackpadGestureID(fingerCount: .three, kind: .tap)
        var settings = TrackpadSettings.default
        settings.mappings = [
            TrackpadGestureMapping(
                gesture: threeFingerTap,
                enabled: true,
                action: .catalogAction(actionId: "mission-control")
            )
        ]

        let shouldSyncRunning = AppDelegateHelpers.shouldSyncNativePreferences(
            previous: settings,
            new: settings,
            isPaused: false
        )
        XCTAssertFalse(shouldSyncRunning, "Unchanged signature while running should not sync")

        let shouldSyncPaused = AppDelegateHelpers.shouldSyncNativePreferences(
            previous: settings,
            new: settings,
            isPaused: true
        )
        XCTAssertFalse(shouldSyncPaused, "Unchanged signature while paused should not sync")
    }
}
