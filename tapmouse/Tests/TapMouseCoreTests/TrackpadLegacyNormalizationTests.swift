@testable import TapMouseCore
import XCTest

final class TrackpadLegacyNormalizationTests: XCTestCase {
    func testNormalizedForAllTrackpadGesturesDoesNotDuplicateLegacyAlias() {
        let legacyGesture = TrackpadGestureID(fingerCount: .one, kind: .topEdgeForceCenterRight)
        let legacyMapping = TrackpadGestureMapping(
            gesture: legacyGesture,
            enabled: true,
            action: .catalogAction(actionId: "mission_control")
        )

        let input = [legacyMapping]
        let normalized = input.normalizedForAllTrackpadGestures()

        let modernGesture = TrackpadGestureID(fingerCount: .one, kind: .topEdgeForceRight)
        let modernMatches = normalized.filter { $0.gesture == modernGesture }
        let legacyMatches = normalized.filter { $0.gesture == legacyGesture }

        XCTAssertEqual(modernMatches.count, 1, "Migrated modern gesture should exist exactly once")
        XCTAssertEqual(modernMatches.first?.enabled, true)
        XCTAssertEqual(legacyMatches.count, 0, "Legacy alias gesture should not be appended as an orphan duplicate")

        let settings = TrackpadSettings(profileName: "LegacyTest", mappings: input)
        XCTAssertEqual(settings.activeCount(for: .one), 1, "Active count should not be inflated by legacy duplicate")
    }
}
