import AppzHotKey
import Foundation
@testable import TapMouseCore
import XCTest

final class TrackpadModelCoverageDisplayStringsTests: XCTestCase {
    func testMouseButtonsAndScrollAndKeyModifiersDisplayStrings() {
        for button in MouseButton.allCases {
            XCTAssertFalse(TapMouseStrings.MouseButtons.displayName(button).isEmpty)
            XCTAssertFalse(TapMouseStrings.MouseButtons.shortName(button).isEmpty)
        }
        for dir in ScrollDirection.allCases {
            XCTAssertFalse(TapMouseStrings.ScrollDirections.displayName(dir).isEmpty)
        }
        for mod in AppzKeyModifier.allCases {
            XCTAssertFalse(TapMouseStrings.KeyModifiers.displayName(mod).isEmpty)
        }
        for trigger in ButtonTrigger.allCases {
            XCTAssertFalse(TapMouseStrings.ButtonTriggers.displayName(trigger).isEmpty)
        }
    }

    func testTrackpadGestureKindsAllDisplayNames() {
        for kind in TrackpadGestureKind.allCases {
            let name = TapMouseStrings.TrackpadGestureKinds.displayName(kind)
            XCTAssertFalse(name.isEmpty, "Kind \(kind) should have non-empty displayName")
        }
    }

    func testTrackpadRuntimeAndCaptureAndConflictDisplayStrings() {
        let supports: [TrackpadRuntimeSupport] = [.supported, .privateRawTouch, .systemOwned, .planned]
        for support in supports {
            XCTAssertFalse(TapMouseStrings.TrackpadRuntimeSupports.displayName(support).isEmpty)
            XCTAssertFalse(TapMouseStrings.TrackpadRuntimeSupports.detail(support).isEmpty)
        }

        let modes: [TrackpadCaptureMode] = [.publicListener, .privateRawTouch]
        for mode in modes {
            XCTAssertFalse(TapMouseStrings.TrackpadCaptureModes.displayName(mode).isEmpty)
        }

        for rule in TrackpadConflictRule.allCases {
            XCTAssertFalse(TapMouseStrings.TrackpadConflictRules.displayName(rule).isEmpty)
        }
    }

    func testTrackpadNativeDefaultsAllBranches() {
        let pairs: [(TrackpadFingerCount, TrackpadGestureKind, String)] = [
            (.one, .tap, "macOS Tap to Click"),
            (.one, .drag, "macOS Drag"),
            (.one, .forceClick, "macOS Force Click"),
            (.one, .cornerTap, "macOS Corner Click"),
            (.two, .tap, "macOS Secondary Click"),
            (.two, .doubleTap, "macOS Smart Zoom"),
            (.three, .tap, "macOS Look Up"),
            (.three, .swipeUp, "macOS Mission Control"),
            (.four, .swipeUp, "macOS Mission Control"),
            (.three, .swipeDown, "macOS App Expose"),
            (.four, .swipeDown, "macOS App Expose"),
            (.three, .swipeLeft, "macOS Space Left"),
            (.four, .swipeLeft, "macOS Space Left"),
            (.three, .swipeRight, "macOS Space Right"),
            (.four, .swipeRight, "macOS Space Right")
        ]

        for (fingers, kind, expected) in pairs {
            let id = TrackpadGestureID(fingerCount: fingers, kind: kind)
            XCTAssertEqual(TapMouseStrings.TrackpadNativeDefaults.displayName(for: id), expected)
        }

        let unmapped = TrackpadGestureID(fingerCount: .two, kind: .swipeUp)
        XCTAssertNil(TapMouseStrings.TrackpadNativeDefaults.displayName(for: unmapped))
    }
}
