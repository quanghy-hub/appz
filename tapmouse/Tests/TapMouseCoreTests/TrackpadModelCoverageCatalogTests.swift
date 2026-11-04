import Foundation
@testable import TapMouseCore
import XCTest

final class TrackpadModelCoverageCatalogTests: XCTestCase {
    func testTrackpadGestureDefinitionAndNativeDefaultModels() throws {
        let def1 = TrackpadGestureDefinition(fingerCount: .one, kind: .tap, detail: "Detail 1")
        XCTAssertEqual(def1.id, "1-tap")
        XCTAssertEqual(def1.detail, "Detail 1")

        let gesture = TrackpadGestureID(fingerCount: .two, kind: .doubleTap)
        let def2 = TrackpadGestureDefinition(gesture: gesture, detail: "Detail 2")
        XCTAssertEqual(def2.id, "2-doubleTap")

        let encodedDef = try JSONEncoder().encode(def1)
        let decodedDef = try JSONDecoder().decode(TrackpadGestureDefinition.self, from: encodedDef)
        XCTAssertEqual(decodedDef, def1)

        let nativeDef = TrackpadNativeDefault(action: .catalogAction(actionId: "test"), displayName: "Test")
        let encodedNative = try JSONEncoder().encode(nativeDef)
        let decodedNative = try JSONDecoder().decode(TrackpadNativeDefault.self, from: encodedNative)
        XCTAssertEqual(decodedNative, nativeDef)
    }

    func testTrackpadGestureCatalogDefinitionsAndUniqueness() {
        let all = TrackpadGestureCatalog.allDefinitions
        XCTAssertFalse(all.isEmpty)

        var seenIDs = Set<String>()
        for def in all {
            XCTAssertFalse(def.id.isEmpty)
            XCTAssertFalse(def.detail.isEmpty)
            XCTAssertTrue(seenIDs.insert(def.id).inserted, "Duplicate gesture ID: \(def.id)")
        }

        for fingerCount in TrackpadFingerCount.allCases {
            let defs = TrackpadGestureCatalog.definitions(for: fingerCount)
            XCTAssertFalse(defs.isEmpty)
            let basic = TrackpadGestureCatalog.basicDefinitions(for: fingerCount)
            for basicDef in basic {
                XCTAssertNil(basicDef.gesture.edgeScope)
                XCTAssertNotEqual(basicDef.gesture.kind.category, .edge)
            }
        }
    }

    func testTrackpadGestureCatalogDefaultActionsAndNativeDefaults() {
        let lookup1 = TrackpadGestureID(fingerCount: .one, kind: .forceClick)
        XCTAssertEqual(TrackpadGestureCatalog.defaultAction(for: lookup1), .catalogAction(actionId: "lookup"))

        let lookup3 = TrackpadGestureID(fingerCount: .three, kind: .tap)
        XCTAssertEqual(TrackpadGestureCatalog.defaultAction(for: lookup3), .catalogAction(actionId: "lookup"))

        let zoom = TrackpadGestureID(fingerCount: .two, kind: .doubleTap)
        XCTAssertEqual(TrackpadGestureCatalog.defaultAction(for: zoom), .catalogAction(actionId: "smart_zoom"))

        let mission3 = TrackpadGestureID(fingerCount: .three, kind: .swipeUp)
        let mission4 = TrackpadGestureID(fingerCount: .four, kind: .swipeUp)
        XCTAssertEqual(TrackpadGestureCatalog.defaultAction(for: mission3), .catalogAction(actionId: "mission_control"))
        XCTAssertEqual(TrackpadGestureCatalog.defaultAction(for: mission4), .catalogAction(actionId: "mission_control"))

        let expose3 = TrackpadGestureID(fingerCount: .three, kind: .swipeDown)
        let expose4 = TrackpadGestureID(fingerCount: .four, kind: .swipeDown)
        XCTAssertEqual(TrackpadGestureCatalog.defaultAction(for: expose3), .catalogAction(actionId: "app_expose"))
        XCTAssertEqual(TrackpadGestureCatalog.defaultAction(for: expose4), .catalogAction(actionId: "app_expose"))

        let spaceLeft3 = TrackpadGestureID(fingerCount: .three, kind: .swipeLeft)
        let spaceLeft4 = TrackpadGestureID(fingerCount: .four, kind: .swipeLeft)
        XCTAssertEqual(TrackpadGestureCatalog.defaultAction(for: spaceLeft3), .catalogAction(actionId: "switch_space_left"))
        XCTAssertEqual(TrackpadGestureCatalog.defaultAction(for: spaceLeft4), .catalogAction(actionId: "switch_space_left"))

        let spaceRight3 = TrackpadGestureID(fingerCount: .three, kind: .swipeRight)
        let spaceRight4 = TrackpadGestureID(fingerCount: .four, kind: .swipeRight)
        XCTAssertEqual(TrackpadGestureCatalog.defaultAction(for: spaceRight3), .catalogAction(actionId: "switch_space_right"))
        XCTAssertEqual(TrackpadGestureCatalog.defaultAction(for: spaceRight4), .catalogAction(actionId: "switch_space_right"))

        let none = TrackpadGestureID(fingerCount: .one, kind: .tap)
        XCTAssertNil(TrackpadGestureCatalog.defaultAction(for: none))

        let nativeTap = TrackpadGestureCatalog.nativeDefault(for: none)
        XCTAssertNotNil(nativeTap)
        XCTAssertEqual(nativeTap?.action, .noAction)

        let invalid = TrackpadGestureID(fingerCount: .two, kind: .swipeUp)
        XCTAssertNil(TrackpadGestureCatalog.nativeDefault(for: invalid))
    }
}
