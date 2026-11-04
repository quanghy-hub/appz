import Foundation
@testable import TapMouseCore
import XCTest

final class SettingsCoverageMappingEngineTests: XCTestCase {
    func testMappingDecisionProperties() {
        XCTAssertFalse(MappingDecision.passThrough.shouldBlockOriginalInput)
        XCTAssertFalse(MappingDecision.passThrough.consumesButtonAction)

        XCTAssertTrue(MappingDecision.block.shouldBlockOriginalInput)
        XCTAssertTrue(MappingDecision.block.consumesButtonAction)

        XCTAssertTrue(MappingDecision.consumeButtonAction(blockOriginalInput: true).shouldBlockOriginalInput)
        XCTAssertFalse(MappingDecision.consumeButtonAction(blockOriginalInput: false).shouldBlockOriginalInput)
        XCTAssertTrue(MappingDecision.consumeButtonAction(blockOriginalInput: false).consumesButtonAction)

        let action = UserAction.catalogAction(actionId: "copy")
        XCTAssertTrue(MappingDecision.executeAction(action, blockOriginalInput: true).shouldBlockOriginalInput)
        XCTAssertFalse(MappingDecision.executeAction(action, blockOriginalInput: false).shouldBlockOriginalInput)
        XCTAssertTrue(MappingDecision.executeAction(action, blockOriginalInput: false).consumesButtonAction)
    }

    func testSystemClockNow() {
        let clock = SystemClock()
        let now1 = clock.now()
        let now2 = Date()
        XCTAssertLessThanOrEqual(abs(now1.timeIntervalSince(now2)), 1.0)
    }

    func testLeftButtonCannotInitiateCombo() {
        let engine = MappingEngine()
        let settings = HoldComboSettings.default
        let decision = engine.handle(.buttonDown(.left), settings: settings)
        XCTAssertEqual(decision, .passThrough)
        XCTAssertNil(engine.activePrimaryButton)
    }

    func testScrollWithoutActivePrimaryPassesThrough() {
        let engine = MappingEngine()
        let settings = HoldComboSettings.default
        let decision = engine.handle(.scroll(.up), settings: settings)
        XCTAssertEqual(decision, .passThrough)
    }

    func testUnmappedSecondaryPassesThrough() {
        let engine = MappingEngine()
        var settings = HoldComboSettings.default
        settings.setLayerEnabled(true, for: .button3)

        _ = engine.handle(.buttonDown(.button3), settings: settings)
        // Middle button is not mapped
        let decision = engine.handle(.buttonDown(.middle), settings: settings)
        XCTAssertEqual(decision, .passThrough)
        XCTAssertFalse(engine.isConsumedSecondary(.middle))

        // Scroll down is not mapped
        let scrollDecision = engine.handle(.scroll(.down), settings: settings)
        XCTAssertEqual(scrollDecision, .passThrough)
    }
}
