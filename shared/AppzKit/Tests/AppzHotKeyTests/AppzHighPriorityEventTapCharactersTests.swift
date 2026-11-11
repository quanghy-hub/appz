import AppKit
@testable import AppzHotKey
import Testing

@Suite("AppzHighPriorityEventTap characters")
struct AppzHighPriorityEventTapCharactersTests {
    private static func event(_ type: NSEvent.EventType, flags: NSEvent.ModifierFlags, characters: String, keyCode: UInt16) -> NSEvent? {
        NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
            context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: keyCode
        )
    }

    /// Pressing ⌘ alone sends flagsChanged; reading charactersIgnoringModifiers on it raises
    /// NSInternalInconsistencyException inside the event tap callback.
    @Test
    func flagsChangedHasNoCharacters() throws {
        let flags = try #require(Self.event(.flagsChanged, flags: .command, characters: "", keyCode: 55))
        #expect(AppzHighPriorityEventTap.keyCharacters(of: flags) == nil)
    }

    @Test
    func keyDownKeepsCharacters() throws {
        let keyDown = try #require(Self.event(.keyDown, flags: .command, characters: "v", keyCode: 9))
        #expect(AppzHighPriorityEventTap.keyCharacters(of: keyDown) == "v")
    }
}
