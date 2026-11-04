import Foundation
@testable import TapMouseCore
import XCTest

final class SettingsCoverageMouseScrollTests: XCTestCase {
    func testActionModeProperties() {
        for mode in MouseScrollActionMode.allCases {
            XCTAssertEqual(mode.id, mode.rawValue)
            XCTAssertFalse(mode.displayName.isEmpty)
        }
        XCTAssertEqual(MouseScrollActionMode.macOSAccelerated.displayName, "macOS")
        XCTAssertEqual(MouseScrollActionMode.lineSteps.displayName, "Lines")
        XCTAssertEqual(MouseScrollActionMode.pixelSteps.displayName, "Pixels")
    }

    func testClampingHelpers() {
        XCTAssertEqual(MouseScrollSettings.clampedLineCount(0), 1)
        XCTAssertEqual(MouseScrollSettings.clampedLineCount(15), 15)
        XCTAssertEqual(MouseScrollSettings.clampedLineCount(100), 20)

        XCTAssertEqual(MouseScrollSettings.clampedPixelCount(-10), 1)
        XCTAssertEqual(MouseScrollSettings.clampedPixelCount(100), 100)
        XCTAssertEqual(MouseScrollSettings.clampedPixelCount(500), 240)
    }

    func testHorizontalActionPixelsProperty() {
        var settings = MouseScrollSettings.default
        settings.horizontalActionPixels = 300
        XCTAssertEqual(settings.horizontalActionPixels, 240)
        XCTAssertEqual(settings.horizontalScrollPixels, 240)

        settings.horizontalActionPixels = -5
        XCTAssertEqual(settings.horizontalActionPixels, 1)
    }

    func testNormalizedHorizontalMode() {
        let settings = MouseScrollSettings(horizontalScrollMode: .macOSAccelerated)
        XCTAssertEqual(settings.horizontalScrollMode, .pixelSteps)

        let settingsWithLegacyMode = MouseScrollSettings(horizontalScrollActionMode: .macOSAccelerated)
        XCTAssertEqual(settingsWithLegacyMode.horizontalScrollMode, .pixelSteps)
    }

    func testDecodingWithLegacyKeysAndFallbacks() throws {
        let json = Data("""
        {
            "invertWheelDirection": true,
            "verticalScrollMode": "lineSteps",
            "verticalScrollLines": 10,
            "verticalScrollPixels": 80,
            "horizontalScrollActionMode": "lineSteps",
            "horizontalActionPixels": 64
        }
        """.utf8)

        let decoded = try JSONDecoder().decode(MouseScrollSettings.self, from: json)
        XCTAssertTrue(decoded.invertWheelDirection)
        XCTAssertEqual(decoded.verticalScrollMode, .lineSteps)
        XCTAssertEqual(decoded.verticalScrollLines, 10)
        XCTAssertEqual(decoded.verticalScrollPixels, 80)
        XCTAssertEqual(decoded.horizontalScrollMode, .lineSteps)
        XCTAssertEqual(decoded.horizontalScrollPixels, 64)
    }

    func testCodableRoundTrip() throws {
        let settings = MouseScrollSettings(
            invertWheelDirection: true,
            verticalScrollMode: .pixelSteps,
            verticalScrollLines: 5,
            verticalScrollPixels: 120,
            horizontalScrollMode: .lineSteps,
            horizontalScrollLines: 4,
            horizontalScrollPixels: 60
        )
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(MouseScrollSettings.self, from: data)
        XCTAssertEqual(decoded, settings)
    }
}
