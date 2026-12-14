import Foundation
@testable import TapMouseCore
import XCTest

final class TrackpadModelCoverageGestureIDTests: XCTestCase {
    func testGestureIDAndDisplayNameFormatting() {
        let plain = TrackpadGestureID(fingerCount: .one, kind: .tap)
        XCTAssertEqual(plain.id, "1-tap")
        XCTAssertEqual(plain.displayName, "1 Finger Tap")

        let scopedCustom = TrackpadGestureID(fingerCount: .two, kind: .tap, edgeScope: .doubleTap)
        XCTAssertEqual(scopedCustom.id, "2-doubleTap-tap")
        XCTAssertEqual(scopedCustom.displayName, "2 Fingers Double Tap Tap")

        let edgeSwipeScopes: [(TrackpadGestureKind, String)] = [
            (.edgeSwipeRight, "Swipe Right"),
            (.edgeSwipeLeft, "Swipe Left"),
            (.edgeSwipeUp, "Swipe Up"),
            (.edgeSwipeDown, "Swipe Down"),
            (.longPress, "Long Press"),
            (.tap, "Tap")
        ]
        for (scope, suffix) in edgeSwipeScopes {
            let id = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: scope)
            let name = id.displayName
            XCTAssertTrue(name.hasSuffix(suffix), "Expected \(name) to end with \(suffix)")
        }
    }

    func testIsScopedEdgePosition() {
        let nonSpecial = TrackpadGestureID(fingerCount: .one, kind: .tap, edgeScope: .edgeSwipeLeft)
        XCTAssertFalse(nonSpecial.isScopedEdgePosition)

        let twoFingerLongPressScoped = TrackpadGestureID(fingerCount: .two, kind: .leftEdgeForceTop, edgeScope: .longPress)
        XCTAssertTrue(twoFingerLongPressScoped.isScopedEdgePosition)
        let oneFingerLongPressScoped = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: .longPress)
        XCTAssertFalse(oneFingerLongPressScoped.isScopedEdgePosition)

        let oneFingerEdgeSwipeScoped = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: .edgeSwipeRight)
        XCTAssertTrue(oneFingerEdgeSwipeScoped.isScopedEdgePosition)
        let twoFingerEdgeSwipeScoped = TrackpadGestureID(fingerCount: .two, kind: .leftEdgeForceTop, edgeScope: .edgeSwipeRight)
        XCTAssertFalse(twoFingerEdgeSwipeScoped.isScopedEdgePosition)

        let unscopedSpecial = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop)
        XCTAssertFalse(unscopedSpecial.isScopedEdgePosition)
    }

    func testRuntimeSupportAndCanRunMatrix() {
        let scoped = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: .edgeSwipeRight)
        XCTAssertEqual(scoped.runtimeSupport(captureMode: .privateRawTouch), .privateRawTouch)
        XCTAssertTrue(scoped.canRun(captureMode: .privateRawTouch))

        let otherScoped = TrackpadGestureID(fingerCount: .two, kind: .tap, edgeScope: .swipeUp)
        XCTAssertEqual(otherScoped.runtimeSupport(captureMode: .privateRawTouch), .planned)

        let systemOwnedGesture = TrackpadGestureID(fingerCount: .three, kind: .swipeUp)
        // #39: was .systemOwned under publicListener; private mode handles it.
        XCTAssertEqual(systemOwnedGesture.runtimeSupport(captureMode: .privateRawTouch), .privateRawTouch)

        let twoTap = TrackpadGestureID(fingerCount: .two, kind: .tap)
        XCTAssertEqual(twoTap.runtimeSupport(captureMode: .privateRawTouch), .privateRawTouch)

        let oneTap = TrackpadGestureID(fingerCount: .one, kind: .tap)
        XCTAssertEqual(oneTap.runtimeSupport(captureMode: .privateRawTouch), .privateRawTouch)

        let edgeSwipe = TrackpadGestureID(fingerCount: .one, kind: .edgeSwipeLeft)
        XCTAssertEqual(edgeSwipe.runtimeSupport(captureMode: .privateRawTouch), .privateRawTouch)

        let unhandled = TrackpadGestureID(fingerCount: .two, kind: .swipeUp)
        XCTAssertEqual(unhandled.runtimeSupport(captureMode: .privateRawTouch), .planned)

        XCTAssertNotNil(TrackpadGestureID(fingerCount: .one, kind: .tap).nativeDefault)
        XCTAssertNil(TrackpadGestureID(fingerCount: .two, kind: .swipeUp).nativeDefault)
    }
}
