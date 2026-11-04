import Foundation
@testable import TapMouseCore
import XCTest

final class TrackpadModelCoverageEnumsTests: XCTestCase {
    func testTrackpadRuntimeSupportProperties() throws {
        let cases: [TrackpadRuntimeSupport] = [.supported, .privateRawTouch, .systemOwned, .planned]
        for item in cases {
            XCTAssertFalse(item.displayName.isEmpty)
            XCTAssertFalse(item.detail.isEmpty)
            let encoded = try JSONEncoder().encode(item)
            let decoded = try JSONDecoder().decode(TrackpadRuntimeSupport.self, from: encoded)
            XCTAssertEqual(decoded, item)
        }
        XCTAssertTrue(TrackpadRuntimeSupport.supported.canRunWithPublicListener)
        XCTAssertFalse(TrackpadRuntimeSupport.privateRawTouch.canRunWithPublicListener)
        XCTAssertFalse(TrackpadRuntimeSupport.systemOwned.canRunWithPublicListener)
        XCTAssertFalse(TrackpadRuntimeSupport.planned.canRunWithPublicListener)

        XCTAssertTrue(TrackpadRuntimeSupport.supported.canRunWithPrivateRecognizer)
        XCTAssertTrue(TrackpadRuntimeSupport.privateRawTouch.canRunWithPrivateRecognizer)
        XCTAssertFalse(TrackpadRuntimeSupport.systemOwned.canRunWithPrivateRecognizer)
        XCTAssertFalse(TrackpadRuntimeSupport.planned.canRunWithPrivateRecognizer)
    }

    func testTrackpadCaptureModeProperties() throws {
        XCTAssertEqual(TrackpadCaptureMode.allCases, [.privateRawTouch])
        let modes: [TrackpadCaptureMode] = [.publicListener, .privateRawTouch]
        for mode in modes {
            XCTAssertEqual(mode.id, mode.rawValue)
            XCTAssertFalse(mode.displayName.isEmpty)
            let encoded = try JSONEncoder().encode(mode)
            let decoded = try JSONDecoder().decode(TrackpadCaptureMode.self, from: encoded)
            XCTAssertEqual(decoded, mode)
        }
    }

    func testFingerCountAndCategories() {
        for count in TrackpadFingerCount.allCases {
            XCTAssertEqual(count.id, count.rawValue)
            XCTAssertFalse(count.displayName.isEmpty)
        }
        XCTAssertEqual(TrackpadFingerCount.one.displayName, "1 Finger")
        XCTAssertEqual(TrackpadFingerCount.two.displayName, "2 Fingers")

        for category in TrackpadGestureCategory.allCases {
            XCTAssertEqual(category.id, category.rawValue)
            XCTAssertEqual(category.displayName, category.rawValue)
        }
    }

    func testGestureKindClassificationAndProperties() {
        for kind in TrackpadGestureKind.allCases {
            XCTAssertEqual(kind.id, kind.rawValue)
            XCTAssertFalse(kind.displayName.isEmpty)
            _ = kind.category
        }
        XCTAssertEqual(TrackpadGestureKind.tap.category, .tap)
        XCTAssertEqual(TrackpadGestureKind.swipeUp.category, .swipe)
        XCTAssertEqual(TrackpadGestureKind.scrollDown.category, .scroll)
        XCTAssertEqual(TrackpadGestureKind.drag.category, .drag)
        XCTAssertEqual(TrackpadGestureKind.edgeSwipeLeft.category, .edge)

        XCTAssertTrue(TrackpadGestureKind.edgeSwipeLeft.isEdgeSwipeKind)
        XCTAssertTrue(TrackpadGestureKind.edgeSwipeRight.isEdgeSwipeKind)
        XCTAssertTrue(TrackpadGestureKind.edgeSwipeUp.isEdgeSwipeKind)
        XCTAssertTrue(TrackpadGestureKind.edgeSwipeDown.isEdgeSwipeKind)
        XCTAssertFalse(TrackpadGestureKind.tap.isEdgeSwipeKind)

        XCTAssertTrue(TrackpadGestureKind.longPress.isSpecialPositionScopeKind)
        XCTAssertTrue(TrackpadGestureKind.edgeSwipeLeft.isSpecialPositionScopeKind)
        XCTAssertFalse(TrackpadGestureKind.tap.isSpecialPositionScopeKind)

        let specialKinds: [TrackpadGestureKind] = [
            .leftEdgeForceTop, .leftEdgeForceMiddle, .leftEdgeForceBottom,
            .topEdgeForceLeft, .topEdgeForceCenterLeft, .topEdgeForceRight,
            .bottomEdgeForceLeft, .bottomEdgeForceCenterLeft, .bottomEdgeForceRight
        ]
        for kind in specialKinds {
            XCTAssertTrue(kind.isOneFingerSpecialPositionKind)
        }
        XCTAssertFalse(TrackpadGestureKind.topEdgeForceCenterRight.isOneFingerSpecialPositionKind)
        XCTAssertFalse(TrackpadGestureKind.bottomEdgeForceCenterRight.isOneFingerSpecialPositionKind)
        XCTAssertFalse(TrackpadGestureKind.rightEdgeForceTop.isOneFingerSpecialPositionKind)
        XCTAssertFalse(TrackpadGestureKind.tap.isOneFingerSpecialPositionKind)

        let edgeGesture = TrackpadGestureID(fingerCount: .two, kind: .edgeSwipeRight)
        let scoped = TrackpadGestureKind.tap.scoped(to: edgeGesture)
        XCTAssertEqual(scoped.fingerCount, .two)
        XCTAssertEqual(scoped.kind, .tap)
        XCTAssertEqual(scoped.edgeScope, .edgeSwipeRight)
    }
}
