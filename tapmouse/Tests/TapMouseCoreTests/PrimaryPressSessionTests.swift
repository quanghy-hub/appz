@testable import MacMouseCore
import XCTest

final class PrimaryPressSessionTests: XCTestCase {
    func testMouseButtonHoldComboPrimaryCapability() {
        XCTAssertFalse(MouseButton.left.canBeHoldComboPrimary)
        XCTAssertTrue(MouseButton.button3.canBeHoldComboPrimary)
        XCTAssertTrue(MouseButton.button4.canBeHoldComboPrimary)
    }

    func testMouseButtonCGButtonNumbers() {
        XCTAssertEqual(MouseButton.left.rawValue, 0)
        XCTAssertEqual(MouseButton.right.rawValue, 1)
        XCTAssertEqual(MouseButton.middle.rawValue, 2)
    }

    func testMouseButtonAllCasesCovered() {
        XCTAssertGreaterThanOrEqual(MouseButton.allCases.count, 5)
    }
}
