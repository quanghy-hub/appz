@testable import TapMouseCore
import XCTest

final class TrackpadMappingLookupTests: XCTestCase {
    func testIsScopedEdgePositionRequiresEdgeScope() {
        let unscoped = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: nil)
        XCTAssertFalse(unscoped.isScopedEdgePosition)

        let scoped = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: .edgeSwipeRight)
        XCTAssertTrue(scoped.isScopedEdgePosition)

        let twoFingerHold = TrackpadGestureID(fingerCount: .two, kind: .leftEdgeForceTop, edgeScope: .longPress)
        XCTAssertTrue(twoFingerHold.isScopedEdgePosition)

        let oneFingerHold = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: .longPress)
        XCTAssertFalse(oneFingerHold.isScopedEdgePosition)
    }

    func testMappingLookupFallbackForUnscopedConfiguration() {
        var settings = TrackpadSettings.default
        let unscopedGesture = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: nil)
        let action = UserAction.catalogAction(actionId: "mission_control")
        settings.upsertMapping(gesture: unscopedGesture, enabled: true, action: action)

        let emittedGesture = TrackpadGestureID(
            fingerCount: .one,
            kind: .leftEdgeForceTop,
            edgeScope: .edgeSwipeRight
        )
        let matched = settings.mapping(for: emittedGesture)
        XCTAssertNotNil(matched)
        XCTAssertEqual(matched?.action, action)
        XCTAssertEqual(matched?.enabled, true)
    }

    func testMappingLookupExactMatchPreferredOverFallback() {
        var settings = TrackpadSettings.default
        let unscopedGesture = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: nil)
        let unscopedAction = UserAction.catalogAction(actionId: "show_desktop")
        settings.upsertMapping(gesture: unscopedGesture, enabled: true, action: unscopedAction)

        let scopedGesture = TrackpadGestureID(
            fingerCount: .one,
            kind: .leftEdgeForceTop,
            edgeScope: .edgeSwipeRight
        )
        let scopedAction = UserAction.catalogAction(actionId: "mission_control")
        settings.upsertMapping(gesture: scopedGesture, enabled: true, action: scopedAction)

        let matched = settings.mapping(for: scopedGesture)
        XCTAssertNotNil(matched)
        XCTAssertEqual(matched?.action, scopedAction)
    }

    func testEnsureMappingAndUpsertDoNotDropUserGestures() {
        var settings = TrackpadSettings.default
        let customGesture = TrackpadGestureID(fingerCount: .two, kind: .swipeUp)
        let customAction = UserAction.catalogAction(actionId: "new_tab")

        settings.upsertMapping(gesture: customGesture, enabled: true, action: customAction)

        let found = settings.mapping(for: customGesture)
        XCTAssertNotNil(found)
        XCTAssertEqual(found?.action, customAction)
        XCTAssertEqual(found?.enabled, true)
    }
}
