@testable import TapMouseCore
import XCTest

final class HoldComboTimingClampTests: XCTestCase {
    func testScrollStepThresholdClampedToMinimumOneInInit() {
        let timingZero = HoldComboTiming(scrollStepThreshold: 0)
        XCTAssertEqual(timingZero.scrollStepThreshold, 1)

        let timingNegative = HoldComboTiming(scrollStepThreshold: -10)
        XCTAssertEqual(timingNegative.scrollStepThreshold, 1)
    }

    func testScrollRepeatIntervalMSClampedToRangeInInit() {
        let timingBelowMin = HoldComboTiming(scrollRepeatIntervalMS: 10)
        XCTAssertEqual(timingBelowMin.scrollRepeatIntervalMS, 20)

        let timingAboveMax = HoldComboTiming(scrollRepeatIntervalMS: 5000)
        XCTAssertEqual(timingAboveMax.scrollRepeatIntervalMS, 1000)
    }

    func testScrollStepThresholdClampedInDecoder() throws {
        let json = """
        {"scrollStepThreshold": 0, "scrollRepeatIntervalMS": 80}
        """
        let decoded = try JSONDecoder().decode(HoldComboTiming.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.scrollStepThreshold, 1)
    }

    func testScrollRepeatIntervalMSClampedInDecoder() throws {
        let jsonBelow = """
        {"scrollStepThreshold": 1, "scrollRepeatIntervalMS": 5}
        """
        let decodedBelow = try JSONDecoder().decode(HoldComboTiming.self, from: Data(jsonBelow.utf8))
        XCTAssertEqual(decodedBelow.scrollRepeatIntervalMS, 20)

        let jsonAbove = """
        {"scrollStepThreshold": 1, "scrollRepeatIntervalMS": 2000}
        """
        let decodedAbove = try JSONDecoder().decode(HoldComboTiming.self, from: Data(jsonAbove.utf8))
        XCTAssertEqual(decodedAbove.scrollRepeatIntervalMS, 1000)
    }
}
