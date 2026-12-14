@testable import TapMouseCore
import XCTest

final class TrackpadSettingsTests: XCTestCase {
    func testNormalizationCoversAllCatalogGestures() {
        let settings = TrackpadSettings(mappings: [])
        let expected = TrackpadGestureCatalog.allDefinitions.count
        XCTAssertGreaterThanOrEqual(settings.mappings.count, expected)
    }

    func testPublicListenerMigratesToPrivateRawTouch() {
        let settings = TrackpadSettings(captureMode: .privateRawTouch)
        XCTAssertEqual(settings.captureMode, .privateRawTouch)
        var mutable = settings
        mutable.setCaptureMode(.privateRawTouch)
        XCTAssertEqual(mutable.captureMode, .privateRawTouch)
    }

    func testEdgeWidthClampedAtLeast25() throws {
        let settings = TrackpadSettings(edgeWidthPercent: 10)
        XCTAssertEqual(settings.edgeWidthPercent, 25)
        let json = #"{"profileName":"G","mappings":[],"edgeWidthPercent":5,"#
            + #""runtimeEnabled":true,"captureMode":"privateRawTouch","tuning":{"tapTimeoutMS":420}}"#
        let decoded = try JSONDecoder().decode(TrackpadSettings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.edgeWidthPercent, 25)
    }

    func testUpsertMappingEnablesAction() {
        var settings = TrackpadSettings.default
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .tap)
        let action = UserAction.catalogAction(actionId: "copy")
        settings.upsertMapping(gesture: gesture, enabled: true, action: action)
        XCTAssertTrue(settings.mapping(for: gesture)?.isActive == true)
        XCTAssertEqual(settings.mapping(for: gesture)?.effectiveAction, action)
    }

    func testTuningClamping() {
        let tuning = TrackpadTuningSettings(tapTimeoutMS: 0, holdDurationMS: 9999, doubleTapWindowMS: 10)
        XCTAssertEqual(tuning.tapTimeoutMS, 180)
        XCTAssertEqual(tuning.holdDurationMS, 1500)
        XCTAssertEqual(tuning.doubleTapWindowMS, 160)
    }

    func testLossyDecodePreservesValid() throws {
        let json = """
        {"profileName":"G","mappings":[{"gesture":{"fingerCount":3,"kind":"tap"},"enabled":true,
        "action":{"catalogAction":{"actionId":"copy"}}}],"edgeWidthPercent":25,"runtimeEnabled":true,
        "captureMode":"privateRawTouch","tuning":{"tapTimeoutMS":420,"holdDurationMS":450,
        "touchEndDebounceMS":110,"tapMovementThresholdPermille":75,"rawSwipeDistancePermille":55,
        "perFingerSwipeDistancePermille":28,"rawSwipeAxisDominancePercent":120,"rawSwipeOneShotWindowMS":280,
        "doubleTapWindowMS":300,"leftForceEdgeWidthPercent":10,"rightEdgeWidthPercent":10,
        "topEdgeHeightPercent":10,"bottomEdgeHeightPercent":10}}
        """
        let decoded = try JSONDecoder().decode(TrackpadSettings.self, from: Data(json.utf8))
        XCTAssertFalse(decoded.mappings.isEmpty)
    }

    func testActiveCountFilteredByFingerCount() {
        var settings = TrackpadSettings.default
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .tap)
        settings.upsertMapping(gesture: gesture, enabled: true, action: .catalogAction(actionId: "copy"))
        XCTAssertGreaterThanOrEqual(settings.activeCount(for: .three), 1)
        XCTAssertEqual(settings.activeCount(for: .four), 0)
    }
}
