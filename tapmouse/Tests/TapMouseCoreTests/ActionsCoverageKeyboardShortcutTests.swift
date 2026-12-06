import AppzHotKey
import TapMouseCore
import XCTest

final class ActionsCoverageKeyboardShortcutTests: XCTestCase {
    func testKeyModifierDisplayNames() {
        for mod in AppzKeyModifier.allCases {
            XCTAssertFalse(mod.displayName.isEmpty)
        }
    }

    func testModifierOrderingAndDeduplication() {
        // Feed in reverse order with duplicates
        let sc = AppzShortcut.tapMouse(
            modifiers: [.function, .shift, .option, .control, .command, .command, .shift],
            keyCode: 8,
            keyLabel: "C"
        )
        // `AppzShortcut` chuẩn hoá Control → Option → Shift → Command → Function, bỏ trùng lặp.
        let expected: [AppzKeyModifier] = [.control, .option, .shift, .command, .function]
        XCTAssertEqual(sc.modifiers, expected)
    }

    func testArrowNavigationKeysAutomaticallyAddFunctionModifier() {
        // Arrow keyCode 123..126 without explicit .function
        let leftArrow = AppzShortcut.tapMouse(modifiers: [.command], keyCode: 123, keyLabel: "Left")
        XCTAssertTrue(leftArrow.modifiers.contains(.function))

        let downArrow = AppzShortcut.tapMouse(modifiers: [], keyCode: 125, keyLabel: "Down")
        XCTAssertTrue(downArrow.modifiers.contains(.function))

        // Arrow keyLabel casing variations without arrow keyCode
        let upByLabel = AppzShortcut.tapMouse(modifiers: [.control], keyCode: 999, keyLabel: "Up")
        XCTAssertTrue(upByLabel.modifiers.contains(.function))

        let rightByLabel = AppzShortcut.tapMouse(modifiers: [], keyCode: 999, keyLabel: "RIGHT")
        XCTAssertTrue(rightByLabel.modifiers.contains(.function))

        // Non-arrow key should NOT add .function
        let regularKey = AppzShortcut.tapMouse(modifiers: [.command], keyCode: 8, keyLabel: "C")
        XCTAssertFalse(regularKey.modifiers.contains(.function))
    }

    func testDisplayStringAndModifierOnly() {
        let scWithKey = AppzShortcut.tapMouse(modifiers: [.command, .shift], keyCode: 9, keyLabel: "V")
        XCTAssertFalse(scWithKey.isModifierOnly)
        XCTAssertTrue(scWithKey.displayString.contains("V"))

        let scModifierOnly = AppzShortcut.tapMouse(modifiers: [.command, .option], keyCode: 0, keyLabel: "")
        XCTAssertTrue(scModifierOnly.isModifierOnly)
        XCTAssertFalse(scModifierOnly.displayString.contains("+  +"))

        let emptyShortcut = AppzShortcut.tapMouse(modifiers: [], keyCode: 0, keyLabel: "")
        XCTAssertFalse(emptyShortcut.isModifierOnly)
        XCTAssertEqual(emptyShortcut.displayString, "")
    }

    func testCodableRoundTrip() throws {
        let original = AppzShortcut.tapMouse(modifiers: [.command, .option], keyCode: 124, keyLabel: "Right")
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AppzShortcut.self, from: data)
        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.keyCode, 124)
        XCTAssertEqual(decoded.keyLabel, "Right")
    }

    /// Config đang lưu của người dùng (`~/Library/Application Support/TapMouse/config.json`) có đúng shape cũ
    /// `{modifiers, keyCode, keyLabel}` — phải decode được sang `AppzShortcut` mà không đổi khoá JSON.
    func testLegacyJSONSampleDecodesIntoSharedShortcut() throws {
        let json = Data("""
        {"modifiers": ["command", "option"], "keyCode": 5, "keyLabel": "G"}
        """.utf8)
        let decoded = try JSONDecoder().decode(AppzShortcut.self, from: json)
        XCTAssertEqual(decoded.modifiers, [.option, .command])
        XCTAssertEqual(decoded.keyCode, 5)
        XCTAssertEqual(decoded.keyLabel, "G")
        XCTAssertEqual(decoded.displayString, "⌥⌘ G")
    }

    func testLegacyJSONToleratesUnknownModifiersAndMissingFields() throws {
        let json = Data("""
        {"modifiers": ["hyper", "control"], "keyCode": 12}
        """.utf8)
        let decoded = try JSONDecoder().decode(AppzShortcut.self, from: json)
        XCTAssertEqual(decoded.modifiers, [.control])
        XCTAssertEqual(decoded.keyCode, 12)
        XCTAssertEqual(decoded.keyLabel, "")
    }
}
