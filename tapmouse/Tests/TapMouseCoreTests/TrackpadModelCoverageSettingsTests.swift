import AppzHotKey
import Foundation
@testable import TapMouseCore
import XCTest

final class TrackpadModelCoverageSettingsTests: XCTestCase {
    func testMappingActionPropertiesAndCodable() throws {
        let nativeGesture = TrackpadGestureID(fingerCount: .one, kind: .tap)
        var mapping = TrackpadGestureMapping(gesture: nativeGesture, enabled: false)
        XCTAssertEqual(mapping.id, nativeGesture.id)
        XCTAssertNil(mapping.effectiveAction)
        XCTAssertFalse(mapping.isActive)
        XCTAssertTrue(mapping.usesSystemDefault)
        XCTAssertFalse(mapping.suppressesNativeDefault)

        mapping.enabled = true
        mapping.action = .catalogAction(actionId: "lookup")
        XCTAssertEqual(mapping.effectiveAction, .catalogAction(actionId: "lookup"))
        XCTAssertTrue(mapping.isActive)
        XCTAssertFalse(mapping.usesSystemDefault)
        XCTAssertTrue(mapping.suppressesNativeDefault)

        let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: 8, keyLabel: "C")
        let shortcutMapping = TrackpadGestureMapping(
            gesture: nativeGesture,
            enabled: true,
            action: nil,
            shortcut: shortcut
        )
        XCTAssertEqual(shortcutMapping.effectiveAction, UserAction.customShortcut(shortcut))

        let encoded = try JSONEncoder().encode(shortcutMapping)
        let decoded = try JSONDecoder().decode(TrackpadGestureMapping.self, from: encoded)
        XCTAssertEqual(decoded, shortcutMapping)
    }

    func testAdvancedSettingsAndEnums() throws {
        for rule in TrackpadConflictRule.allCases {
            XCTAssertEqual(rule.id, rule.rawValue)
            XCTAssertFalse(rule.displayName.isEmpty)
        }
        for sens in TrackpadSensitivity.allCases {
            XCTAssertEqual(sens.id, sens.rawValue)
        }

        let adv = TrackpadGestureAdvancedSettings(
            sensitivity: .high,
            minimumDistance: 45,
            maximumDurationMS: 600,
            holdDurationMS: 500,
            cooldownMS: 400,
            conflictRule: .preferCustom,
            requiredModifiers: [.command]
        )
        let encoded = try JSONEncoder().encode(adv)
        let decoded = try JSONDecoder().decode(TrackpadGestureAdvancedSettings.self, from: encoded)
        XCTAssertEqual(decoded, adv)

        let emptyJSON = Data("{}".utf8)
        let decodedDefaults = try JSONDecoder().decode(TrackpadGestureAdvancedSettings.self, from: emptyJSON)
        XCTAssertEqual(decodedDefaults.sensitivity, .medium)
    }

    func testTrackpadSettingsInitMutationAndQueries() throws {
        var settings = TrackpadSettings(
            profileName: "Custom",
            edgeWidthPercent: 10,
            captureMode: .publicListener
        )
        XCTAssertEqual(settings.edgeWidthPercent, 25)
        XCTAssertEqual(settings.captureMode, .privateRawTouch)
        XCTAssertTrue(settings.runtimeEnabled)

        settings.setRuntimeEnabled(false)
        XCTAssertFalse(settings.runtimeEnabled)
        settings.setCaptureMode(.publicListener)
        XCTAssertEqual(settings.captureMode, .privateRawTouch)

        let testGesture = TrackpadGestureID(fingerCount: .three, kind: .swipeUp)
        settings.upsertMapping(gesture: testGesture, enabled: true, action: .catalogAction(actionId: "mission_control"))
        XCTAssertEqual(settings.activeCount(for: .three), 1)
        XCTAssertEqual(settings.activeCount(for: .three, captureMode: .privateRawTouch), 1)
        XCTAssertEqual(settings.activeCount(for: .three, captureMode: .publicListener), 0)

        let lookup = settings.mapping(for: testGesture)
        XCTAssertNotNil(lookup)
        XCTAssertEqual(lookup?.action, .catalogAction(actionId: "mission_control"))

        // Special position kind lookup
        let specialUnscoped = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop)
        let specialScoped = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: .edgeSwipeRight)
        XCTAssertNotNil(settings.mapping(for: specialUnscoped))
        XCTAssertNotNil(settings.mapping(for: specialScoped))

        settings.clearAction(for: testGesture)
        XCTAssertEqual(settings.mapping(for: testGesture)?.action, .noAction)

        settings.resetToSystemDefault(for: testGesture)
        XCTAssertEqual(settings.mapping(for: testGesture)?.action, .noAction)
        XCTAssertFalse(settings.mapping(for: testGesture)?.enabled ?? true)

        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(TrackpadSettings.self, from: encoded)
        XCTAssertEqual(decoded.profileName, "Custom")
    }

    func testLegacyAliasesNormalization() {
        let legacyTop = TrackpadGestureMapping(
            gesture: TrackpadGestureID(fingerCount: .one, kind: .topEdgeForceCenterRight),
            enabled: true,
            action: .catalogAction(actionId: "custom_top")
        )
        let legacyBottom = TrackpadGestureMapping(
            gesture: TrackpadGestureID(fingerCount: .one, kind: .bottomEdgeForceCenterRight),
            enabled: true,
            action: .catalogAction(actionId: "custom_bottom")
        )
        let extraCustom = TrackpadGestureMapping(
            gesture: TrackpadGestureID(fingerCount: .two, kind: .swipeUp),
            enabled: true,
            action: .catalogAction(actionId: "extra")
        )

        let list = [legacyTop, legacyBottom, extraCustom]
        let normalized = list.normalizedForAllTrackpadGestures()

        let mappedTop = normalized.first { $0.gesture == TrackpadGestureID(fingerCount: .one, kind: .topEdgeForceRight) }
        XCTAssertEqual(mappedTop?.action, .catalogAction(actionId: "custom_top"))

        let mappedBottom = normalized.first { $0.gesture == TrackpadGestureID(fingerCount: .one, kind: .bottomEdgeForceRight) }
        XCTAssertEqual(mappedBottom?.action, .catalogAction(actionId: "custom_bottom"))

        let mappedExtra = normalized.first { $0.gesture == TrackpadGestureID(fingerCount: .two, kind: .swipeUp) }
        XCTAssertEqual(mappedExtra?.action, .catalogAction(actionId: "extra"))
    }
}
