import Foundation
@testable import TapMouseCore
import XCTest

final class SettingsCoverageMouseButtonTests: XCTestCase {
    func testMouseButtonPropertiesAndWarnings() {
        for button in MouseButton.allCases {
            XCTAssertEqual(button.id, button.rawValue)
            XCTAssertFalse(button.displayName.isEmpty)
            XCTAssertFalse(button.shortName.isEmpty)
        }

        XCTAssertTrue(MouseButton.left.needsPrimaryWarning)
        XCTAssertTrue(MouseButton.right.needsPrimaryWarning)
        XCTAssertFalse(MouseButton.middle.needsPrimaryWarning)
        XCTAssertFalse(MouseButton.button3.needsPrimaryWarning)
        XCTAssertFalse(MouseButton.button4.needsPrimaryWarning)

        XCTAssertFalse(MouseButton.left.canBeHoldComboPrimary)
        XCTAssertTrue(MouseButton.right.canBeHoldComboPrimary)
        XCTAssertTrue(MouseButton.middle.canBeHoldComboPrimary)
        XCTAssertTrue(MouseButton.button3.canBeHoldComboPrimary)
        XCTAssertTrue(MouseButton.button4.canBeHoldComboPrimary)
    }

    func testScrollDirectionProperties() {
        for direction in ScrollDirection.allCases {
            XCTAssertEqual(direction.id, direction.rawValue)
            XCTAssertFalse(direction.displayName.isEmpty)
        }
    }

    func testSecondaryInputIdsAndDisplayNames() {
        let buttonSec = SecondaryInput.button(.middle)
        XCTAssertEqual(buttonSec.id, "button-2")
        XCTAssertEqual(buttonSec.displayName, MouseButton.middle.displayName)

        let scrollSec = SecondaryInput.scroll(.up)
        XCTAssertEqual(scrollSec.id, "scroll-up")
        XCTAssertEqual(scrollSec.displayName, ScrollDirection.up.displayName)
    }

    func testSecondaryInputCodableRoundTrip() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let inputs: [SecondaryInput] = [
            .button(.button3),
            .scroll(.down)
        ]

        for input in inputs {
            let data = try encoder.encode(input)
            let decoded = try decoder.decode(SecondaryInput.self, from: data)
            XCTAssertEqual(decoded, input)
        }
    }

    func testSecondaryInputCatalog() {
        let excluded = MouseButton.middle
        let buttonInputs = SecondaryInputCatalog.buttonInputs(excluding: excluded)
        XCTAssertEqual(buttonInputs.count, MouseButton.allCases.count - 1)
        XCTAssertFalse(buttonInputs.contains(.button(excluded)))

        let scrollInputs = SecondaryInputCatalog.scrollInputs
        XCTAssertEqual(scrollInputs.count, ScrollDirection.allCases.count)
        XCTAssertTrue(scrollInputs.contains(.scroll(.up)))
        XCTAssertTrue(scrollInputs.contains(.scroll(.down)))

        let allInputs = SecondaryInputCatalog.allInputs(excluding: excluded)
        XCTAssertEqual(allInputs.count, buttonInputs.count + scrollInputs.count)
    }
}
