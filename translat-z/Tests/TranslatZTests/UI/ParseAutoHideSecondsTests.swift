import XCTest

@MainActor
final class ParseAutoHideSecondsTests: XCTestCase {
    func testParseAutoHideSeconds_tableTests() {
        // "5s" -> 5
        XCTAssertEqual(SettingsLogic.parseAutoHideSeconds("5s"), 5, "\"5s\" should parse as 5")
        // "5" -> 5
        XCTAssertEqual(SettingsLogic.parseAutoHideSeconds("5"), 5, "\"5\" should parse as 5")
        // "off" -> 0
        XCTAssertEqual(SettingsLogic.parseAutoHideSeconds("off"), 0, "\"off\" should parse as 0")
        // "5ms" -> nil (non-numeric suffix remains after stripping one trailing s)
        XCTAssertNil(SettingsLogic.parseAutoHideSeconds("5ms"), "\"5ms\" should return nil")
        // "5 seconds" -> nil (space and letters)
        XCTAssertNil(SettingsLogic.parseAutoHideSeconds("5 seconds"), "\"5 seconds\" should return nil")
    }
}
