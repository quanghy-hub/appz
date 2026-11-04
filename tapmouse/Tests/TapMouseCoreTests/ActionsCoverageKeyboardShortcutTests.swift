import TapMouseCore
import XCTest

final class ActionsCoverageKeyboardShortcutTests: XCTestCase {
    func testKeyModifierDisplayNames() {
        for mod in KeyModifier.allCases {
            XCTAssertFalse(mod.displayName.isEmpty)
        }
    }

    func testModifierOrderingAndDeduplication() {
        // Feed in reverse order with duplicates
        let sc = KeyboardShortcut(
            modifiers: [.function, .shift, .option, .control, .command, .command, .shift],
            keyCode: 8,
            keyLabel: "C"
        )
        let expected: [KeyModifier] = [.command, .control, .option, .shift, .function]
        XCTAssertEqual(sc.modifiers, expected)
    }

    func testArrowNavigationKeysAutomaticallyAddFunctionModifier() {
        // Arrow keyCode 123..126 without explicit .function
        let leftArrow = KeyboardShortcut(modifiers: [.command], keyCode: 123, keyLabel: "Left")
        XCTAssertTrue(leftArrow.modifiers.contains(.function))

        let downArrow = KeyboardShortcut(modifiers: [], keyCode: 125, keyLabel: "Down")
        XCTAssertTrue(downArrow.modifiers.contains(.function))

        // Arrow keyLabel casing variations without arrow keyCode
        let upByLabel = KeyboardShortcut(modifiers: [.control], keyCode: 999, keyLabel: "Up")
        XCTAssertTrue(upByLabel.modifiers.contains(.function))

        let rightByLabel = KeyboardShortcut(modifiers: [], keyCode: 999, keyLabel: "RIGHT")
        XCTAssertTrue(rightByLabel.modifiers.contains(.function))

        // Non-arrow key should NOT add .function
        let regularKey = KeyboardShortcut(modifiers: [.command], keyCode: 8, keyLabel: "C")
        XCTAssertFalse(regularKey.modifiers.contains(.function))
    }

    func testDisplayStringAndModifierOnly() {
        let scWithKey = KeyboardShortcut(modifiers: [.command, .shift], keyCode: 9, keyLabel: "V")
        XCTAssertFalse(scWithKey.isModifierOnly)
        XCTAssertTrue(scWithKey.displayString.contains("V"))

        let scModifierOnly = KeyboardShortcut(modifiers: [.command, .option], keyCode: 0, keyLabel: "")
        XCTAssertTrue(scModifierOnly.isModifierOnly)
        XCTAssertFalse(scModifierOnly.displayString.contains("+  +"))

        let emptyShortcut = KeyboardShortcut(modifiers: [], keyCode: 0, keyLabel: "")
        XCTAssertFalse(emptyShortcut.isModifierOnly)
        XCTAssertEqual(emptyShortcut.displayString, "")
    }

    func testCodableRoundTrip() throws {
        let original = KeyboardShortcut(modifiers: [.command, .option], keyCode: 124, keyLabel: "Right")
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(KeyboardShortcut.self, from: data)
        XCTAssertEqual(decoded, original)
        XCTAssertEqual(decoded.keyCode, 124)
        XCTAssertEqual(decoded.keyLabel, "Right")
    }
}
