import AppzHotKey
import Foundation
@testable import TapMouseCore
import XCTest

final class SettingsCoverageButtonActionTests: XCTestCase {
    func testButtonTriggerProperties() {
        for trigger in ButtonTrigger.allCases {
            XCTAssertEqual(trigger.id, trigger.rawValue)
            XCTAssertFalse(trigger.displayName.isEmpty)
        }
    }

    func testButtonActionMappingEffectiveActionAndIsActive() {
        var mapping = ButtonActionMapping(trigger: .singleClick, enabled: true)
        XCTAssertNil(mapping.effectiveAction)
        XCTAssertFalse(mapping.isActive)

        let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: 8, keyLabel: "C")
        mapping.shortcut = shortcut
        XCTAssertEqual(mapping.effectiveAction, .customShortcut(shortcut))
        XCTAssertTrue(mapping.isActive)

        let action = UserAction.catalogAction(actionId: "copy")
        mapping.action = action
        XCTAssertEqual(mapping.effectiveAction, action)
        XCTAssertTrue(mapping.isActive)

        mapping.enabled = false
        XCTAssertFalse(mapping.isActive)
        XCTAssertEqual(mapping.id, ButtonTrigger.singleClick.id)
    }

    func testButtonActionProfileAndSettingsUpsertClear() {
        var settings = ButtonActionSettings()
        XCTAssertEqual(settings.profiles.count, MouseButton.allCases.count)

        // Clear shortcut on missing button / mapping
        settings.clearShortcut(button: .middle, trigger: .doubleClick)

        // Upsert shortcut on existing profile
        let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: 9, keyLabel: "V")
        settings.upsertMapping(button: .middle, trigger: .doubleClick, enabled: true, shortcut: shortcut)
        let mapping = settings.mapping(button: .middle, trigger: .doubleClick)
        XCTAssertEqual(mapping?.effectiveAction, .customShortcut(shortcut))
        XCTAssertTrue(mapping?.isActive == true)

        // Upsert action
        let action = UserAction.catalogAction(actionId: "paste")
        settings.upsertMapping(button: .middle, trigger: .doubleClick, enabled: true, action: action)
        XCTAssertEqual(settings.mapping(button: .middle, trigger: .doubleClick)?.action, action)

        // Clear shortcut
        settings.clearShortcut(button: .middle, trigger: .doubleClick)
        let clearedMapping = settings.mapping(button: .middle, trigger: .doubleClick)
        XCTAssertFalse(clearedMapping?.enabled ?? true)
        XCTAssertNil(clearedMapping?.action)

        // Profile id and active mappings
        if let profile = settings.profile(for: .middle) {
            XCTAssertEqual(profile.id, MouseButton.middle.rawValue)
            XCTAssertEqual(profile.activeMappings.count, 0)
        }
    }

    func testButtonActionTimingInvariantsAndClamps() {
        var timing = ButtonActionTiming(doubleClickWindowMS: 300, minimumDoubleClickIntervalMS: 100, longHoldDelayMS: 500)
        XCTAssertEqual(timing.doubleClickWindow, 0.3)
        XCTAssertEqual(timing.minimumDoubleClickInterval, 0.1)
        XCTAssertEqual(timing.longHoldDelay, 0.5)

        // Set minimum double click interval clamped to doubleClickWindowMS - 40
        timing.setMinimumDoubleClickIntervalMS(500)
        XCTAssertEqual(timing.minimumDoubleClickIntervalMS, 260) // 300 - 40 = 260

        // Lowering doubleClickWindowMS re-clamps minimumDoubleClickIntervalMS
        timing.setDoubleClickWindowMS(200)
        XCTAssertEqual(timing.doubleClickWindowMS, 200)
        XCTAssertEqual(timing.minimumDoubleClickIntervalMS, 160) // 200 - 40 = 160

        timing.setLongHoldDelayMS(2000)
        XCTAssertEqual(timing.longHoldDelayMS, 1500)
        timing.setLongHoldDelayMS(100)
        XCTAssertEqual(timing.longHoldDelayMS, 250)
    }

    func testCodableRoundTrip() throws {
        var settings = ButtonActionSettings.default
        settings.upsertMapping(button: .button3, trigger: .longHold, enabled: true, action: .catalogAction(actionId: "missionControl"))
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(ButtonActionSettings.self, from: data)
        XCTAssertEqual(decoded, settings)
    }
}
