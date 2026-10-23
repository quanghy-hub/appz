import Testing
import Foundation
import AppKit
@testable import AppzHotKey
import AppzFoundation

@Suite("AppzHotKey Tests")
struct AppzHotKeyTests {
    @Test
    func testAppzShortcutCreationAndParsing() {
        let shortcut = AppzShortcut(modifiers: [.command, .shift], keyCode: 0, keyLabel: "A")
        #expect(shortcut.displayString == "⇧⌘ A")
        #expect(shortcut.storageString == "shift+command+a")

        let parsed = AppzShortcut.parse("cmd+shift+a")
        #expect(parsed != nil)
        #expect(parsed?.keyCode == 0)
        #expect(parsed?.modifiers.contains(.command) == true)
        #expect(parsed?.modifiers.contains(.shift) == true)
    }

    @Test
    func testGlobalHotKeyNeedsKeyAndCarbonModifier() {
        #expect(AppzShortcut(modifiers: [.option], keyCode: 2, keyLabel: "D").isValidGlobalHotKey)
        #expect(!AppzShortcut(modifiers: [], keyCode: 2, keyLabel: "D").isValidGlobalHotKey)
        #expect(!AppzShortcut(modifiers: [.function], keyCode: 2, keyLabel: "D").isValidGlobalHotKey)
        #expect(!AppzShortcut(modifiers: [.option], keyCode: 58, keyLabel: "").isValidGlobalHotKey)

        #expect(AppzShortcut.parseGlobalHotKey("option+d")?.keyCode == 2)
        #expect(AppzShortcut.parseGlobalHotKey("d") == nil)
        #expect(AppzShortcut.parseGlobalHotKey("option") == nil)
    }

    @Test
    func testAppzKeyResolverSpecialKeys() {
        #expect(AppzKeyNameResolver.keyCode(for: "space") == 49)
        #expect(AppzKeyNameResolver.keyCode(for: "return") == 36)
        #expect(AppzKeyNameResolver.keyCode(for: "esc") == 53)
        #expect(AppzKeyNameResolver.label(for: 49, charactersIgnoringModifiers: " ") == "Space")
        #expect(AppzKeyNameResolver.label(for: 36, charactersIgnoringModifiers: "") == "Return")
    }

    // MARK: - Modifier Ordering and Normalization

    @Test
    func testModifierOrderNormalization() {
        // Regardless of input order, modifiers should be sorted: Control -> Option -> Shift -> Command -> Function
        let shortcut = AppzShortcut(modifiers: [.command, .control, .shift, .option], keyCode: 0, keyLabel: "A")
        #expect(shortcut.modifiers[0] == .control)
        #expect(shortcut.modifiers[1] == .option)
        #expect(shortcut.modifiers[2] == .shift)
        #expect(shortcut.modifiers[3] == .command)
    }

    @Test
    func testDuplicateModifiersAreDeduped() {
        let shortcut = AppzShortcut(modifiers: [.command, .command, .shift, .shift], keyCode: 0, keyLabel: "A")
        #expect(shortcut.modifiers.filter { $0 == .command }.count == 1)
        #expect(shortcut.modifiers.filter { $0 == .shift }.count == 1)
    }

    @Test
    func testSingleModifierDisplayString() {
        let cmd = AppzShortcut(modifiers: [.command], keyCode: 0, keyLabel: "A")
        #expect(cmd.displayString == "⌘ A")

        let ctrl = AppzShortcut(modifiers: [.control], keyCode: 0, keyLabel: "A")
        #expect(ctrl.displayString == "⌃ A")

        let opt = AppzShortcut(modifiers: [.option], keyCode: 0, keyLabel: "A")
        #expect(opt.displayString == "⌥ A")

        let shift = AppzShortcut(modifiers: [.shift], keyCode: 0, keyLabel: "A")
        #expect(shift.displayString == "⇧ A")
    }

    @Test
    func testNoModifiersDisplayString() {
        let shortcut = AppzShortcut(modifiers: [], keyCode: 0, keyLabel: "A")
        #expect(shortcut.displayString == "A")
    }

    @Test
    func testAllModifiersDisplayString() {
        // Control -> Option -> Shift -> Command -> Function
        let shortcut = AppzShortcut(modifiers: [.command, .option, .control, .shift, .function], keyCode: 0, keyLabel: "A")
        #expect(shortcut.displayString == "⌃⌥⇧⌘fn A")
    }

    // MARK: - StorageString

    @Test
    func testStorageStringFormat() {
        let shortcut = AppzShortcut(modifiers: [.command, .option], keyCode: 14, keyLabel: "E")
        #expect(shortcut.storageString == "option+command+e")
    }

    @Test
    func testStorageStringNoModifiers() {
        let shortcut = AppzShortcut(modifiers: [], keyCode: 49, keyLabel: "Space")
        #expect(shortcut.storageString == "space")
    }

    // MARK: - Codable roundtrip

    @Test
    func testCodableRoundtrip() throws {
        let original = AppzShortcut(modifiers: [.command, .shift], keyCode: 0, keyLabel: "A")
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AppzShortcut.self, from: data)
        #expect(decoded == original)
        #expect(decoded.modifiers == original.modifiers)
        #expect(decoded.keyCode == original.keyCode)
        #expect(decoded.keyLabel == original.keyLabel)
    }

    @Test
    func testCodableRoundtripSpecialKeys() throws {
        let original = AppzShortcut(modifiers: [.control, .option], keyCode: 49, keyLabel: "Space")
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AppzShortcut.self, from: data)
        #expect(decoded == original)
    }

    // MARK: - Hashable / Equatable

    @Test
    func testHashableEquality() {
        let s1 = AppzShortcut(modifiers: [.command], keyCode: 0, keyLabel: "A")
        let s2 = AppzShortcut(modifiers: [.command], keyCode: 0, keyLabel: "A")
        #expect(s1 == s2)
        #expect(s1.hashValue == s2.hashValue)
    }

    @Test
    func testHashableInequality() {
        let s1 = AppzShortcut(modifiers: [.command], keyCode: 0, keyLabel: "A")
        let s2 = AppzShortcut(modifiers: [.shift], keyCode: 0, keyLabel: "A")
        #expect(s1 != s2)
    }

    @Test
    func testShortcutUsableAsSetKey() {
        let s1 = AppzShortcut(modifiers: [.command], keyCode: 0, keyLabel: "A")
        let s2 = AppzShortcut(modifiers: [.command], keyCode: 0, keyLabel: "A")
        let s3 = AppzShortcut(modifiers: [.shift], keyCode: 0, keyLabel: "A")
        let set: Set<AppzShortcut> = [s1, s2, s3]
        #expect(set.count == 2)
    }

    // MARK: - Parse edge cases

    @Test
    func testParseCommandShorthand() {
        let s = AppzShortcut.parse("cmd+a")
        #expect(s?.modifiers.contains(.command) == true)
        #expect(s?.keyCode == 0)
    }

    @Test
    func testParseControlShorthand() {
        let s = AppzShortcut.parse("ctrl+space")
        #expect(s?.modifiers.contains(.control) == true)
        #expect(s?.keyCode == 49)
    }

    @Test
    func testParseAltShorthand() {
        let s = AppzShortcut.parse("alt+z")
        #expect(s?.modifiers.contains(.option) == true)
        #expect(s?.keyCode == 6)
    }

    @Test
    func testParseReturnKey() {
        let s = AppzShortcut.parse("cmd+return")
        #expect(s?.keyCode == 36)
        #expect(s?.modifiers.contains(.command) == true)
    }

    @Test
    func testParseEnterAlias() {
        let s = AppzShortcut.parse("cmd+enter")
        #expect(s?.keyCode == 36)
    }

    @Test
    func testParseEscapeKey() {
        let s = AppzShortcut.parse("esc")
        #expect(s?.keyCode == 53)
        #expect(s?.modifiers.isEmpty == true)
    }

    @Test
    func testParseInvalidKeyReturnsNil() {
        let s = AppzShortcut.parse("cmd+unknownXYZ")
        #expect(s == nil)
    }

    @Test
    func testParseUnicodeSymbols() {
        // ⌘ symbol form
        let s = AppzShortcut.parse("⌘+a")
        #expect(s?.modifiers.contains(.command) == true)
        #expect(s?.keyCode == 0)
    }

    @Test
    func testParseFunctionKeys() {
        #expect(AppzShortcut.parse("f1")?.keyCode == 122)
        #expect(AppzShortcut.parse("f12")?.keyCode == 111)
        #expect(AppzShortcut.parse("cmd+f5")?.keyCode == 96)
    }

    @Test
    func testParseArrowKeys() {
        #expect(AppzShortcut.parse("left")?.keyCode == 123)
        #expect(AppzShortcut.parse("right")?.keyCode == 124)
        #expect(AppzShortcut.parse("up")?.keyCode == 126)
        #expect(AppzShortcut.parse("down")?.keyCode == 125)
    }

    @Test
    func testParseDeleteAndBackspace() {
        #expect(AppzShortcut.parse("delete")?.keyCode == 51)
        #expect(AppzShortcut.parse("backspace")?.keyCode == 51)
    }

    // MARK: - AppzKeyNameResolver label edge cases

    @Test
    func testLabelFallbackForUnknownKeyCode() {
        // keyCode 200 has no special label; fallback uses charactersIgnoringModifiers
        let label = AppzKeyNameResolver.label(for: 200, charactersIgnoringModifiers: "x")
        #expect(label == "X")
    }

    @Test
    func testLabelFallbackKeyCodeStringWhenNoCharacters() {
        let label = AppzKeyNameResolver.label(for: 200, charactersIgnoringModifiers: nil)
        #expect(label == "Key(200)")
    }

    @Test
    func testLabelFallbackEmptyCharacters() {
        let label = AppzKeyNameResolver.label(for: 200, charactersIgnoringModifiers: "")
        #expect(label == "Key(200)")
    }

    @Test
    func testLabelSpecialKeysCoverage() {
        #expect(AppzKeyNameResolver.label(for: 48, charactersIgnoringModifiers: nil) == "Tab")
        #expect(AppzKeyNameResolver.label(for: 51, charactersIgnoringModifiers: nil) == "Delete")
        #expect(AppzKeyNameResolver.label(for: 53, charactersIgnoringModifiers: nil) == "Esc")
        #expect(AppzKeyNameResolver.label(for: 115, charactersIgnoringModifiers: nil) == "Home")
        #expect(AppzKeyNameResolver.label(for: 116, charactersIgnoringModifiers: nil) == "PageUp")
        #expect(AppzKeyNameResolver.label(for: 117, charactersIgnoringModifiers: nil) == "FwdDelete")
        #expect(AppzKeyNameResolver.label(for: 119, charactersIgnoringModifiers: nil) == "End")
        #expect(AppzKeyNameResolver.label(for: 121, charactersIgnoringModifiers: nil) == "PageDown")
        #expect(AppzKeyNameResolver.label(for: 123, charactersIgnoringModifiers: nil) == "←")
        #expect(AppzKeyNameResolver.label(for: 124, charactersIgnoringModifiers: nil) == "→")
        #expect(AppzKeyNameResolver.label(for: 125, charactersIgnoringModifiers: nil) == "↓")
        #expect(AppzKeyNameResolver.label(for: 126, charactersIgnoringModifiers: nil) == "↑")
    }

    @Test
    func testKeyCodeForAllAlphabetLetters() {
        let expected: [(String, UInt16)] = [
            ("a", 0), ("s", 1), ("d", 2), ("f", 3), ("h", 4), ("g", 5),
            ("z", 6), ("x", 7), ("c", 8), ("v", 9), ("b", 11), ("q", 12),
            ("w", 13), ("e", 14), ("r", 15), ("y", 16), ("t", 17),
            ("o", 31), ("u", 32), ("i", 34), ("p", 35), ("l", 37),
            ("j", 38), ("k", 40), ("n", 45), ("m", 46)
        ]
        for (letter, code) in expected {
            #expect(AppzKeyNameResolver.keyCode(for: letter) == code, "keyCode for '\(letter)' should be \(code)")
        }
    }

    @Test
    func testKeyCodeForNumericLiterals() {
        // Direct numeric string resolves to that UInt16
        #expect(AppzKeyNameResolver.keyCode(for: "99") == 99)
        #expect(AppzKeyNameResolver.keyCode(for: "0") == 29)  // "0" maps to key code 29
    }

    // MARK: - AppzKeyModifier properties

    @Test
    func testModifierSymbols() {
        #expect(AppzKeyModifier.command.symbol == "⌘")
        #expect(AppzKeyModifier.option.symbol == "⌥")
        #expect(AppzKeyModifier.control.symbol == "⌃")
        #expect(AppzKeyModifier.shift.symbol == "⇧")
        #expect(AppzKeyModifier.function.symbol == "fn")
    }

    @Test
    func testModifierDisplayNames() {
        #expect(AppzKeyModifier.command.displayName == "Command")
        #expect(AppzKeyModifier.option.displayName == "Option")
        #expect(AppzKeyModifier.control.displayName == "Control")
        #expect(AppzKeyModifier.shift.displayName == "Shift")
        #expect(AppzKeyModifier.function.displayName == "Function")
    }

    @Test
    func testModifierRawValues() {
        #expect(AppzKeyModifier.command.rawValue == "command")
        #expect(AppzKeyModifier.option.rawValue == "option")
        #expect(AppzKeyModifier.control.rawValue == "control")
        #expect(AppzKeyModifier.shift.rawValue == "shift")
        #expect(AppzKeyModifier.function.rawValue == "function")
    }

    @Test
    func testModifierInitFromRawValue() {
        #expect(AppzKeyModifier(rawValue: "command") == .command)
        #expect(AppzKeyModifier(rawValue: "option") == .option)
        #expect(AppzKeyModifier(rawValue: "control") == .control)
        #expect(AppzKeyModifier(rawValue: "shift") == .shift)
        #expect(AppzKeyModifier(rawValue: "function") == .function)
        #expect(AppzKeyModifier(rawValue: "unknown") == nil)
    }

    @Test
    func testFunctionModifierCarbonFlagIsZero() {
        // .function has no Carbon mapping, returns 0
        #expect(AppzKeyModifier.function.carbonFlag == 0)
    }

    @Test
    func testCarbonModifiersMask() {
        let shortcut = AppzShortcut(modifiers: [], keyCode: 0, keyLabel: "A")
        #expect(shortcut.carbonModifiers == 0)

        let withCmd = AppzShortcut(modifiers: [.command], keyCode: 0, keyLabel: "A")
        #expect(withCmd.carbonModifiers != 0)
    }

    @Test
    func testCarbonModifiersCombined() {
        let cmdShift = AppzShortcut(modifiers: [.command, .shift], keyCode: 0, keyLabel: "A")
        let cmdOnly = AppzShortcut(modifiers: [.command], keyCode: 0, keyLabel: "A")
        let shiftOnly = AppzShortcut(modifiers: [.shift], keyCode: 0, keyLabel: "A")

        // Combined should include both flags
        #expect(cmdShift.carbonModifiers & cmdOnly.carbonModifiers == cmdOnly.carbonModifiers)
        #expect(cmdShift.carbonModifiers & shiftOnly.carbonModifiers == shiftOnly.carbonModifiers)
    }

    // MARK: - NSEvent.ModifierFlags extension

    @Test
    func testNSEventModifierFlagsExtraction() {
        var flags: NSEvent.ModifierFlags = []
        flags.insert(.command)
        flags.insert(.shift)
        let modifiers = flags.appzKeyModifiers
        #expect(modifiers.contains(.command))
        #expect(modifiers.contains(.shift))
        #expect(!modifiers.contains(.control))
        #expect(!modifiers.contains(.option))
    }

    @Test
    func testNSEventModifierFlagsOrder() {
        var flags: NSEvent.ModifierFlags = []
        flags.insert(.command)
        flags.insert(.control)
        flags.insert(.option)
        flags.insert(.shift)
        let modifiers = flags.appzKeyModifiers
        // Expected order: control -> option -> shift -> command
        #expect(modifiers[0] == .control)
        #expect(modifiers[1] == .option)
        #expect(modifiers[2] == .shift)
        #expect(modifiers[3] == .command)
    }

    @Test
    func testNSEventModifierFlagsEmpty() {
        let flags: NSEvent.ModifierFlags = []
        let modifiers = flags.appzKeyModifiers
        #expect(modifiers.isEmpty)
    }

    // MARK: - Description

    @Test
    func testDescriptionMatchesDisplayString() {
        let shortcut = AppzShortcut(modifiers: [.command, .shift], keyCode: 0, keyLabel: "A")
        #expect(shortcut.description == shortcut.displayString)
    }
}
