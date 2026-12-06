import AppzHotKey
@testable import TapMouseCore
import XCTest

final class ButtonActionSettingsTests: XCTestCase {
    func testNormalizationCoversAllButtons() {
        let settings = ButtonActionSettings(profiles: [], timing: .default)
        XCTAssertEqual(settings.profiles.count, MouseButton.allCases.count)
        for button in MouseButton.allCases {
            XCTAssertNotNil(settings.profile(for: button))
        }
    }

    func testNormalizationCoversAllTriggers() {
        let profile = ButtonActionProfile(button: .left, mappings: [])
        XCTAssertEqual(profile.mappings.count, ButtonTrigger.allCases.count)
    }

    func testEffectiveActionPrefersActionOverShortcut() {
        let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: 0, keyLabel: "A")
        let action = UserAction.catalogAction(actionId: "copy")
        let mapping = ButtonActionMapping(trigger: .singleClick, enabled: true, action: action, shortcut: shortcut)
        XCTAssertEqual(mapping.effectiveAction, action)
    }

    func testIsActiveRequiresEnabledAndExecutable() {
        var mapping = ButtonActionMapping(trigger: .singleClick, enabled: false, action: .catalogAction(actionId: "copy"))
        XCTAssertFalse(mapping.isActive)
        mapping.enabled = true
        XCTAssertTrue(mapping.isActive)
        mapping.action = .noAction
        XCTAssertFalse(mapping.isActive)
    }

    func testUpsertMappingCreatesProfileIfMissing() {
        var settings = ButtonActionSettings()
        settings.profiles.removeAll { $0.button == .left }
        settings.upsertMapping(button: .left, trigger: .singleClick, enabled: true, action: .catalogAction(actionId: "copy"))
        XCTAssertNotNil(settings.profile(for: .left))
        XCTAssertTrue(settings.mapping(button: .left, trigger: .singleClick)?.isActive == true)
    }

    func testClearShortcutDisablesAndClears() {
        var settings = ButtonActionSettings()
        settings.upsertMapping(button: .left, trigger: .singleClick, enabled: true, action: .catalogAction(actionId: "copy"))
        let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: 0, keyLabel: "A")
        settings.upsertMapping(button: .left, trigger: .singleClick, enabled: true, shortcut: shortcut)
        settings.clearShortcut(button: .left, trigger: .singleClick)
        let mapping = settings.mapping(button: .left, trigger: .singleClick)
        XCTAssertEqual(mapping?.enabled, false)
        XCTAssertNil(mapping?.action)
        XCTAssertNil(mapping?.shortcut)
    }

    func testTimingClamping() {
        let timing = ButtonActionTiming(doubleClickWindowMS: 10, minimumDoubleClickIntervalMS: 2000, longHoldDelayMS: 9999)
        XCTAssertEqual(timing.doubleClickWindowMS, 200)
        XCTAssertEqual(timing.longHoldDelayMS, 1500)
        XCTAssertLessThanOrEqual(timing.minimumDoubleClickIntervalMS, timing.doubleClickWindowMS - 40)
    }

    func testMinimumDoubleClickIntervalAllowsFiveMsAndDisabled() {
        XCTAssertEqual(ButtonActionTiming(minimumDoubleClickIntervalMS: 5).minimumDoubleClickIntervalMS, 5)
        XCTAssertEqual(ButtonActionTiming(minimumDoubleClickIntervalMS: 0).minimumDoubleClickIntervalMS, 0)

        var timing = ButtonActionTiming()
        timing.setMinimumDoubleClickIntervalMS(5)
        XCTAssertEqual(timing.minimumDoubleClickIntervalMS, 5)
        timing.setMinimumDoubleClickIntervalMS(0)
        XCTAssertEqual(timing.minimumDoubleClickIntervalMS, 0)
    }

    func testEncodeDecodePreservesSettings() throws {
        var settings = ButtonActionSettings.default
        settings.upsertMapping(button: .right, trigger: .doubleClick, enabled: true, action: .catalogAction(actionId: "paste"))
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(ButtonActionSettings.self, from: data)
        XCTAssertEqual(decoded.mapping(button: .right, trigger: .doubleClick)?.effectiveAction, .catalogAction(actionId: "paste"))
    }

    func testLossyDecodeKeepsValidMappings() throws {
        let json = """
        {"profiles":[{"button":0,"mappings":[{"trigger":"singleClick","enabled":true,
        "action":{"catalogAction":{"actionId":"copy"}}}]}],
        "timing":{"doubleClickWindowMS":320,"minimumDoubleClickIntervalMS":80,"longHoldDelayMS":500}}
        """
        let decoded = try JSONDecoder().decode(ButtonActionSettings.self, from: Data(json.utf8))
        XCTAssertFalse(decoded.profiles.isEmpty)
        XCTAssertEqual(decoded.timing.doubleClickWindowMS, 320)
    }

    /// Config cũ lưu shortcut dạng `{modifiers, keyCode, keyLabel}` và không có `.function` cho phím mũi tên:
    /// decode phải giữ nguyên phím và thêm lại `.function` như lúc ghi.
    func testLegacyShortcutJSONDecodesWithArrowFunction() throws {
        let json = """
        {"profiles":[{"button":0,"mappings":[{"trigger":"singleClick","enabled":true,
        "shortcut":{"modifiers":["command","option"],"keyCode":126,"keyLabel":"Up"}}]}]}
        """
        let decoded = try JSONDecoder().decode(ButtonActionSettings.self, from: Data(json.utf8))
        let shortcut = decoded.mapping(button: .left, trigger: .singleClick)?.shortcut
        XCTAssertEqual(shortcut?.modifiers, [.option, .command, .function])
        XCTAssertEqual(shortcut?.keyCode, 126)
        XCTAssertEqual(shortcut?.keyLabel, "Up")
        XCTAssertEqual(shortcut?.isModifierOnly, false)
    }
}
