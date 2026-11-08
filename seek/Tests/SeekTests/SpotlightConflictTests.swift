import AppzHotKey
import Foundation
import Testing

// MARK: - SpotlightConflictTests (B2)

// All tests use an injected reader closure — the real system domain is never read.

@Suite("SpotlightConflict")
struct SpotlightConflictTests {
    // MARK: - Helpers

    private static let cmdSpace = AppzShortcut(modifiers: [.command], keyCode: 49, keyLabel: "Space")
    private static let optSpace = AppzShortcut(modifiers: [.option], keyCode: 49, keyLabel: "Space")
    private static let cmdK = AppzShortcut(modifiers: [.command], keyCode: 40, keyLabel: "K")

    private static func enabledDict() -> [String: Any]? {
        ["64": ["enabled": true]]
    }

    private static func disabledDict() -> [String: Any]? {
        ["64": ["enabled": false]]
    }

    // MARK: - isSpotlightHotKeyEnabled

    @Test func spotlightIsEnabledWhenDictSaysEnabled() {
        #expect(SpotlightConflict.isSpotlightHotKeyEnabled(reader: { Self.enabledDict() }) == true)
    }

    @Test func spotlightIsDisabledWhenDictSaysDisabled() {
        #expect(SpotlightConflict.isSpotlightHotKeyEnabled(reader: { Self.disabledDict() }) == false)
    }

    @Test func conservativeFallbackWhenDictionaryIsMissing() {
        // Reader returns nil — should default to `true` (conservative: assume conflict).
        #expect(SpotlightConflict.isSpotlightHotKeyEnabled(reader: { nil }) == true)
    }

    @Test func conservativeFallbackWhenKey64IsMissing() {
        // Dictionary present but doesn't contain key "64".
        #expect(SpotlightConflict.isSpotlightHotKeyEnabled(reader: { ["63": ["enabled": false]] }) == true)
    }

    // MARK: - conflicts(with:reader:)

    @Test func cmdSpaceConflictsWhenSpotlightIsEnabled() {
        #expect(SpotlightConflict.conflicts(with: Self.cmdSpace, reader: { Self.enabledDict() }) == true)
    }

    @Test func cmdSpaceDoesNotConflictWhenSpotlightIsDisabled() {
        #expect(SpotlightConflict.conflicts(with: Self.cmdSpace, reader: { Self.disabledDict() }) == false)
    }

    @Test func optSpaceDoesNotConflict() {
        // Not Cmd+Space — no conflict regardless of system setting.
        #expect(SpotlightConflict.conflicts(with: Self.optSpace, reader: { Self.enabledDict() }) == false)
    }

    @Test func nonSpaceShortcutDoesNotConflict() {
        #expect(SpotlightConflict.conflicts(with: Self.cmdK, reader: { Self.enabledDict() }) == false)
    }

    @Test func nilShortcutDoesNotConflict() {
        #expect(SpotlightConflict.conflicts(with: nil, reader: { Self.enabledDict() }) == false)
    }

    @Test func conservativeFallbackForCmdSpaceWhenDictMissing() {
        // Should treat as "enabled" (conflict) when dictionary is nil.
        #expect(SpotlightConflict.conflicts(with: Self.cmdSpace, reader: { nil }) == true)
    }
}
