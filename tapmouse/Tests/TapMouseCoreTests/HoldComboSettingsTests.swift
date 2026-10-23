@testable import TapMouseCore
import XCTest

final class HoldComboSettingsTests: XCTestCase {
    func testDefaultLayersContainAllButtons() {
        let settings = HoldComboSettings.default
        XCTAssertEqual(settings.layers.count, MouseButton.allCases.count)
    }

    func testNormalizationFillsMissingButtons() {
        let settings = HoldComboSettings(layers: [])
        XCTAssertEqual(settings.layers.count, MouseButton.allCases.count)
    }

    func testOnlyHoldComboPrimaryCanBeEnabled() {
        var settings = HoldComboSettings.default
        settings.setLayerEnabled(true, for: .left)
        XCTAssertFalse(settings.layer(for: .left)?.enabled == true)
        settings.setLayerEnabled(true, for: .button3)
        XCTAssertTrue(settings.layer(for: .button3)?.enabled == true)
    }

    func testUpsertAndDecode() throws {
        var settings = HoldComboSettings.default
        let action = UserAction.catalogAction(actionId: "mission_control")
        settings.upsertMapping(primaryButton: .button3, secondary: .button(.right), enabled: true, action: action)
        let mapping = settings.mapping(primaryButton: .button3, secondary: .button(.right))
        XCTAssertEqual(mapping?.effectiveAction, action)
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(HoldComboSettings.self, from: data)
        XCTAssertEqual(decoded.mapping(primaryButton: .button3, secondary: .button(.right))?.effectiveAction, action)
    }

    func testScrollMappingEnabledRequiresAction() {
        var layer = HoldLayer(primaryButton: .button3, enabled: true)
        layer.secondaryMappings = [SecondaryMapping(secondary: .scroll(.up), enabled: true, action: .noAction)]
        XCTAssertFalse(layer.secondaryMappings.first?.isActive == true)
    }

    func testBlockOriginalSecondaryInputDefaultTrue() {
        XCTAssertTrue(HoldComboSettings.default.blockOriginalSecondaryInput)
    }
}
