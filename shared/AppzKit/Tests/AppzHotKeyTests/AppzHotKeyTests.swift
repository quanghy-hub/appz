import Testing
import Foundation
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
    func testAppzKeyResolverSpecialKeys() {
        #expect(AppzKeyNameResolver.keyCode(for: "space") == 49)
        #expect(AppzKeyNameResolver.keyCode(for: "return") == 36)
        #expect(AppzKeyNameResolver.keyCode(for: "esc") == 53)
        #expect(AppzKeyNameResolver.label(for: 49, charactersIgnoringModifiers: " ") == "Space")
        #expect(AppzKeyNameResolver.label(for: 36, charactersIgnoringModifiers: "") == "Return")
    }
}
