import AppzHotKey
import Foundation
import Testing

// MARK: - Key code constants (avoid magic numbers)

private enum KeyCodes {
    static let k: UInt16 = 40 // "K"
    static let command: UInt16 = 55 // left Command key (modifier key, no printable char)
    static let dKey: UInt16 = 2 // "D"
    static let space: UInt16 = 49 // Space bar
}

@MainActor
@Suite("SeekSettings")
struct SeekSettingsTests {
    private let controlOptionK = AppzShortcut(modifiers: [.control, .option], keyCode: KeyCodes.k, keyLabel: "K")

    private func makeDefaults() throws -> (name: String, defaults: UserDefaults) {
        let name = "seek.tests.\(UUID().uuidString)"
        return try (name, #require(UserDefaults(suiteName: name)))
    }

    @Test func freshDefaultsUseDefaultShortcut() throws {
        let (name, defaults) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let settings = SeekSettings(defaults: defaults)
        #expect(settings.shortcut == SeekSettings.defaultShortcut)
    }

    @Test func customShortcutPersistsAcrossInstances() throws {
        let (name, defaults) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let writer = SeekSettings(defaults: defaults)
        writer.shortcut = controlOptionK

        let reader = SeekSettings(defaults: defaults)
        #expect(reader.shortcut == controlOptionK)
    }

    @Test func clearedShortcutPersistsAsNil() throws {
        let (name, defaults) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let writer = SeekSettings(defaults: defaults)
        writer.shortcut = nil

        let reader = SeekSettings(defaults: defaults)
        #expect(reader.shortcut == nil)
    }

    @Test func smartPasteIsOnByDefault() throws {
        let (name, defaults) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        #expect(SeekSettings(defaults: defaults).smartPasteEnabled)
    }

    @Test func disabledSmartPastePersistsAcrossInstances() throws {
        let (name, defaults) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let writer = SeekSettings(defaults: defaults)
        writer.smartPasteEnabled = false

        let reader = SeekSettings(defaults: defaults)
        #expect(reader.smartPasteEnabled == false)
    }

    @Test func defaultShortcutIsOptionSpace() {
        let optionSpace = AppzShortcut(modifiers: [.option], keyCode: KeyCodes.space, keyLabel: "Space")
        #expect(SeekSettings.defaultShortcut == optionSpace)
        #expect(SpotlightConflict.conflicts(with: SeekSettings.defaultShortcut) == false)
    }

    @Test func nonSpotlightShortcutsDoNotConflict() {
        #expect(SpotlightConflict.conflicts(with: controlOptionK) == false)
        #expect(SpotlightConflict.conflicts(with: nil) == false)
    }

    // B5: modifier-only shortcut — a valid key code but only modifier keys (no non-modifier modifier set)
    // isValidGlobalHotKey requires !keyLabel.isEmpty AND at least one non-.function modifier.
    // A shortcut with modifiers only: use Space (keyCode 49, label "Space") with modifiers=[.function] only
    // — .function does NOT count, so it fails the "contains non-function modifier" check.
    @Test func modifierOnlyShortcutIsRejected() {
        let controller = SeekHotKeyController(
            onTrigger: {},
            registrar: { _, _ in nil },
            unregistrar: { _ in }
        )
        // keyLabel is non-empty ("Space"), but the only modifier is .function which doesn't count.
        let functionOnly = AppzShortcut(modifiers: [.function], keyCode: KeyCodes.space, keyLabel: "Space")
        #expect(functionOnly.isValidGlobalHotKey == false, "function-only modifier must be rejected")
        #expect(controller.apply(functionOnly) == false)
        #expect(controller.lastError != nil)
    }

    @Test func emptyLabelShortcutIsRejected() {
        let controller = SeekHotKeyController(
            onTrigger: {},
            registrar: { _, _ in nil },
            unregistrar: { _ in }
        )
        // keyCode 55 is the Command key itself; the label is empty when recorded from a key-down event.
        let emptyLabel = AppzShortcut(modifiers: [.command], keyCode: KeyCodes.command, keyLabel: "")
        #expect(emptyLabel.isValidGlobalHotKey == false, "empty label must be rejected")
        #expect(controller.apply(emptyLabel) == false)
        #expect(controller.lastError != nil)
    }

    @Test func plainKeyShortcutIsRejected() {
        let controller = SeekHotKeyController(
            onTrigger: {},
            registrar: { _, _ in nil },
            unregistrar: { _ in }
        )
        let plainD = AppzShortcut(modifiers: [], keyCode: KeyCodes.dKey, keyLabel: "D")

        #expect(controller.apply(plainD) == false)
        #expect(controller.lastError != nil)
    }

    @Test func applyNilSucceeds() {
        let controller = SeekHotKeyController(
            onTrigger: {},
            registrar: { _, _ in nil },
            unregistrar: { _ in }
        )
        #expect(controller.apply(nil) == true)
        #expect(controller.lastError == nil)
    }

    // B1: encode failure rolls back the in-memory shortcut and does NOT persist the new value.
    @Test func encodeFailureRollsBackShortcut() throws {
        let (name, defaults) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let settings = SeekSettings(defaults: defaults)
        let original = settings.shortcut // defaultShortcut

        // Force the encoder to fail after the initial load.
        settings.encode = { _ in throw NSError(domain: "test", code: 1) }
        settings.shortcut = controlOptionK

        // In-memory must have rolled back to the previously persisted value.
        #expect(settings.shortcut == original, "in-memory must roll back after encode failure")

        // Persisted value must still be the original (reload a fresh instance).
        settings.encode = { try JSONEncoder().encode($0) } // restore live encoder
        let reader = SeekSettings(defaults: defaults)
        #expect(reader.shortcut == original, "persisted value must not change on encode failure")
    }

    // B1: successful encode persists and reloads correctly.
    @Test func encodeSuccessPersistsShortcut() throws {
        let (name, defaults) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let settings = SeekSettings(defaults: defaults)
        settings.shortcut = controlOptionK

        let reader = SeekSettings(defaults: defaults)
        #expect(reader.shortcut == controlOptionK)
    }
}
