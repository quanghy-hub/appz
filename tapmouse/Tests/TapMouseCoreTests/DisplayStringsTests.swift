@testable import TapMouseCore
import XCTest

final class DisplayStringsTests: XCTestCase {
    func testScopedSpecialGesturesHaveUniqueDisplayNames() {
        let specialKinds: [TrackpadGestureKind] = [
            .leftEdgeForceTop,
            .leftEdgeForceBottom,
            .topEdgeForceLeft,
            .topEdgeForceCenterLeft,
            .topEdgeForceRight,
            .bottomEdgeForceLeft,
            .bottomEdgeForceCenterLeft,
            .bottomEdgeForceRight
        ]

        let names = specialKinds.map { kind in
            TrackpadGestureID(fingerCount: .one, kind: kind, edgeScope: .edgeSwipeRight).displayName
        }

        let uniqueNames = Set(names)
        XCTAssertEqual(uniqueNames.count, specialKinds.count, "Each special edge zone must have a unique display name")
    }

    func testEdgeForceDisplayNamesDoNotContainLegacyAndAreUnique() {
        let allEdgeForceKinds: [TrackpadGestureKind] = [
            .leftEdgeForceTop, .leftEdgeForceMiddle, .leftEdgeForceBottom,
            .rightEdgeForceTop, .rightEdgeForceMiddle, .rightEdgeForceBottom,
            .topEdgeForceLeft, .topEdgeForceCenterLeft, .topEdgeForceCenterRight, .topEdgeForceRight,
            .bottomEdgeForceLeft, .bottomEdgeForceCenterLeft, .bottomEdgeForceCenterRight, .bottomEdgeForceRight
        ]

        var seenNames = Set<String>()
        for kind in allEdgeForceKinds {
            let name = kind.displayName
            XCTAssertFalse(name.isEmpty, "Name for \(kind) should not be empty")
            XCTAssertFalse(name.contains("Legacy"), "Name for \(kind) should not contain 'Legacy': \(name)")
            XCTAssertFalse(seenNames.contains(name), "Duplicate display name for \(kind): \(name)")
            seenNames.insert(name)
        }
    }

    func testEdgeForceDisplayNamesMatchSwipeDirections() {
        let topKinds: [TrackpadGestureKind] = [
            .topEdgeForceLeft, .topEdgeForceCenterLeft, .topEdgeForceCenterRight, .topEdgeForceRight
        ]
        for kind in topKinds {
            XCTAssertTrue(
                kind.displayName.contains("Swipe Down"),
                "Top edge kind \(kind) should contain 'Swipe Down': \(kind.displayName)"
            )
        }

        let bottomKinds: [TrackpadGestureKind] = [
            .bottomEdgeForceLeft, .bottomEdgeForceCenterLeft, .bottomEdgeForceCenterRight, .bottomEdgeForceRight
        ]
        for kind in bottomKinds {
            XCTAssertTrue(
                kind.displayName.contains("Swipe Up"),
                "Bottom edge kind \(kind) should contain 'Swipe Up': \(kind.displayName)"
            )
        }

        let rightKinds: [TrackpadGestureKind] = [
            .rightEdgeForceTop, .rightEdgeForceMiddle, .rightEdgeForceBottom
        ]
        for kind in rightKinds {
            XCTAssertTrue(
                kind.displayName.contains("Swipe Left"),
                "Right edge kind \(kind) should contain 'Swipe Left': \(kind.displayName)"
            )
        }

        let leftKinds: [TrackpadGestureKind] = [
            .leftEdgeForceTop, .leftEdgeForceMiddle, .leftEdgeForceBottom
        ]
        for kind in leftKinds {
            XCTAssertTrue(
                kind.displayName.contains("Swipe Right"),
                "Left edge kind \(kind) should contain 'Swipe Right': \(kind.displayName)"
            )
        }
    }
}
