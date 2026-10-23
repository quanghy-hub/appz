@testable import TapMouseCore
import XCTest

final class MouseScrollSettingsTests: XCTestCase {
    func testPixelClamping() {
        XCTAssertEqual(MouseScrollSettings.clampedPixelCount(0), 1)
        XCTAssertEqual(MouseScrollSettings.clampedPixelCount(500), 240)
        XCTAssertEqual(MouseScrollSettings.clampedLineCount(0), 1)
        XCTAssertEqual(MouseScrollSettings.clampedLineCount(30), 20)
    }

    func testHorizontalModeNormalization() {
        let settings = MouseScrollSettings(horizontalScrollMode: .macOSAccelerated)
        XCTAssertEqual(settings.horizontalScrollMode, .pixelSteps)
    }

    func testEncodeDecodePreserves() throws {
        var settings = MouseScrollSettings.default
        settings.invertWheelDirection = true
        settings.verticalScrollLines = 10
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(MouseScrollSettings.self, from: data)
        XCTAssertTrue(decoded.invertWheelDirection)
        XCTAssertEqual(decoded.verticalScrollLines, 10)
    }

    func testLegacyHorizontalActionPixelsDecode() throws {
        let json = #"{"invertWheelDirection":false,"verticalScrollMode":"macOSAccelerated","#
            + #""verticalScrollLines":3,"verticalScrollPixels":48,"horizontalActionPixels":77}"#
        let decoded = try JSONDecoder().decode(MouseScrollSettings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.horizontalScrollPixels, 77)
    }
}
