@testable import TapMouseCore
import XCTest

final class MappingEngineTests: XCTestCase {
    private let primary = MouseButton.button3
    private let secondary = MouseButton.right
    private let action = UserAction.catalogAction(actionId: "copy")

    func testActiveComboExecutesAndConsumesSecondaryRelease() {
        let engine = MappingEngine()
        let settings = settings(blockOriginalInput: true)

        XCTAssertEqual(engine.handle(.buttonDown(primary), settings: settings), .passThrough)
        XCTAssertEqual(
            engine.handle(.buttonDown(secondary), settings: settings),
            .executeAction(action, blockOriginalInput: true)
        )
        XCTAssertEqual(
            engine.handle(.buttonUp(secondary), settings: settings),
            .consumeButtonAction(blockOriginalInput: true)
        )
        XCTAssertEqual(engine.executedActions, [action])
    }

    func testComboCanPassOriginalSecondaryInput() {
        let engine = MappingEngine()
        let settings = settings(blockOriginalInput: false)

        _ = engine.handle(.buttonDown(primary), settings: settings)
        XCTAssertEqual(
            engine.handle(.buttonDown(secondary), settings: settings),
            .executeAction(action, blockOriginalInput: false)
        )
        XCTAssertEqual(
            engine.handle(.buttonUp(secondary), settings: settings),
            .consumeButtonAction(blockOriginalInput: false)
        )
    }

    func testPrimaryReleaseClearsActiveCombo() {
        let engine = MappingEngine()
        let settings = settings()

        _ = engine.handle(.buttonDown(primary), settings: settings)
        XCTAssertTrue(engine.isActivePrimary(primary))

        XCTAssertEqual(engine.handle(.buttonUp(primary), settings: settings), .passThrough)
        XCTAssertFalse(engine.isActivePrimary(primary))
        XCTAssertEqual(engine.handle(.buttonDown(secondary), settings: settings), .passThrough)
    }

    func testDisabledPrimaryDoesNotActivateCombo() {
        let engine = MappingEngine()
        var settings = settings()
        settings.setLayerEnabled(false, for: primary)

        XCTAssertEqual(engine.handle(.buttonDown(primary), settings: settings), .passThrough)
        XCTAssertFalse(engine.isActivePrimary(primary))
        XCTAssertEqual(engine.handle(.buttonDown(secondary), settings: settings), .passThrough)
    }

    func testResetClearsActiveStateAndActionHistory() {
        let engine = MappingEngine()
        let settings = settings()
        _ = engine.handle(.buttonDown(primary), settings: settings)
        _ = engine.handle(.buttonDown(secondary), settings: settings)

        engine.reset()

        XCTAssertNil(engine.activePrimaryButton)
        XCTAssertTrue(engine.executedActions.isEmpty)
        XCTAssertEqual(engine.handle(.buttonUp(secondary), settings: settings), .passThrough)
    }

    func testConsumedSecondaryFlagTracksComboLifecycle() {
        let engine = MappingEngine()
        let settings = settings(blockOriginalInput: true)

        XCTAssertFalse(engine.isConsumedSecondary(secondary))
        _ = engine.handle(.buttonDown(primary), settings: settings)
        XCTAssertFalse(engine.isConsumedSecondary(secondary))
        _ = engine.handle(.buttonDown(secondary), settings: settings)
        // DOWN nút phụ bị combo chiếm → dragged của nó phải bị nuốt (I1),
        // nếu không app nhận dragged mà không bao giờ nhận UP → kẹt drag.
        XCTAssertTrue(engine.isConsumedSecondary(secondary))
        _ = engine.handle(.buttonUp(secondary), settings: settings)
        XCTAssertFalse(engine.isConsumedSecondary(secondary))
    }

    private func settings(blockOriginalInput: Bool = true) -> HoldComboSettings {
        HoldComboSettings(
            layers: [
                HoldLayer(
                    primaryButton: primary,
                    enabled: true,
                    secondaryMappings: [
                        SecondaryMapping(
                            secondary: .button(secondary),
                            enabled: true,
                            action: action
                        )
                    ]
                )
            ],
            blockOriginalSecondaryInput: blockOriginalInput
        )
    }
}
