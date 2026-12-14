import AppzHotKey
import Foundation
@testable import TapMouseCore
import XCTest

final class SettingsCoverageHoldComboTests: XCTestCase {
    func testSecondaryMappingProperties() {
        let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: 6, keyLabel: "Z")
        var mapping = SecondaryMapping(secondary: .button(.middle), enabled: true, shortcut: shortcut)
        XCTAssertEqual(mapping.id, SecondaryInput.button(.middle).id)
        XCTAssertEqual(mapping.effectiveAction, UserAction.customShortcut(shortcut))
        XCTAssertTrue(mapping.isActive)

        mapping.action = UserAction.catalogAction(actionId: "copy")
        XCTAssertEqual(mapping.effectiveAction, UserAction.catalogAction(actionId: "copy"))
    }

    func testHoldLayerLeftButtonCannotBeHoldComboPrimary() {
        let leftLayer = HoldLayer(primaryButton: .left, enabled: true)
        XCTAssertFalse(leftLayer.enabled)
        XCTAssertEqual(leftLayer.id, MouseButton.left.rawValue)
        XCTAssertTrue(leftLayer.activeMappings.isEmpty)

        var settings = HoldComboSettings.default
        settings.setLayerEnabled(true, for: .left)
        XCTAssertEqual(settings.layer(for: .left)?.enabled, false)
    }

    func testHoldComboTimingPropertiesAndSetters() {
        var timing = HoldComboTiming(tapActionDelayMS: 100, scrollStepThreshold: 0, scrollRepeatIntervalMS: 10)
        XCTAssertEqual(timing.tapActionDelayMS, 200)
        XCTAssertEqual(timing.scrollStepThreshold, 1)
        XCTAssertEqual(timing.scrollRepeatIntervalMS, 20)
        XCTAssertEqual(timing.tapActionDelay, 0.2)

        timing.setTapActionDelayMS(1000)
        XCTAssertEqual(timing.tapActionDelayMS, 800)
        // #46: scroll setters deleted — clamping via init/didSet only (asserted below).
        XCTAssertEqual(HoldComboTiming(scrollStepThreshold: 5).scrollStepThreshold, 5)
        XCTAssertEqual(HoldComboTiming(scrollRepeatIntervalMS: 2000).scrollRepeatIntervalMS, 1000)

        timing.tapActionDelayMS = 50
        XCTAssertEqual(timing.tapActionDelayMS, 200)
        timing.scrollStepThreshold = -1
        XCTAssertEqual(timing.scrollStepThreshold, 1)
        timing.scrollRepeatIntervalMS = 1500
        XCTAssertEqual(timing.scrollRepeatIntervalMS, 1000)
    }

    func testUpsertAndClearMappings() {
        var settings = HoldComboSettings()
        let secondary = SecondaryInput.scroll(.up)
        let shortcut = AppzShortcut.tapMouse(modifiers: [.option], keyCode: 126, keyLabel: "↑")

        settings.upsertMapping(primaryButton: .button3, secondary: secondary, enabled: true, shortcut: shortcut)
        let retrieved = settings.mapping(primaryButton: .button3, secondary: secondary)
        XCTAssertEqual(retrieved?.effectiveAction, .customShortcut(shortcut))

        let action = UserAction.catalogAction(actionId: "paste")
        settings.upsertMapping(primaryButton: .button3, secondary: secondary, enabled: true, action: action)
        XCTAssertEqual(settings.mapping(primaryButton: .button3, secondary: secondary)?.action, action)

        settings.clearShortcut(primaryButton: .button3, secondary: secondary)
        let cleared = settings.mapping(primaryButton: .button3, secondary: secondary)
        XCTAssertFalse(cleared?.enabled ?? true)
        XCTAssertNil(cleared?.action)
    }

    func testCodableRoundTrip() throws {
        var settings = HoldComboSettings.default
        settings.blockOriginalSecondaryInput = false
        settings.setLayerEnabled(true, for: .button4)
        settings.upsertMapping(primaryButton: .button4, secondary: .button(.middle), enabled: true, action: .catalogAction(actionId: "cut"))

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(HoldComboSettings.self, from: data)
        XCTAssertEqual(decoded, settings)
    }
}
