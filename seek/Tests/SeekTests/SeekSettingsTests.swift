import AppzHotKey
import Foundation
import Testing
@testable import Seek

@MainActor
@Suite("SeekSettings")
struct SeekSettingsTests {
    private let controlOptionK = AppzShortcut(modifiers: [.control, .option], keyCode: 40, keyLabel: "K")

    private func makeDefaults() throws -> (name: String, defaults: UserDefaults) {
        let name = "seek.tests.\(UUID().uuidString)"
        return (name, try #require(UserDefaults(suiteName: name)))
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
        let optionSpace = AppzShortcut(modifiers: [.option], keyCode: 49, keyLabel: "Space")
        #expect(SeekSettings.defaultShortcut == optionSpace)
        #expect(SpotlightConflict.conflicts(with: SeekSettings.defaultShortcut) == false)
    }

    @Test func nonSpotlightShortcutsDoNotConflict() {
        #expect(SpotlightConflict.conflicts(with: controlOptionK) == false)
        #expect(SpotlightConflict.conflicts(with: nil) == false)
    }

    @Test func modifierOnlyShortcutIsRejected() {
        let controller = SeekHotKeyController(onTrigger: {})
        let modifierOnly = AppzShortcut(modifiers: [.command], keyCode: 55, keyLabel: "")

        #expect(controller.apply(modifierOnly) == false)
        #expect(controller.lastError != nil)
    }

    @Test func plainKeyShortcutIsRejected() {
        let controller = SeekHotKeyController(onTrigger: {})
        let plainD = AppzShortcut(modifiers: [], keyCode: 2, keyLabel: "D")

        #expect(controller.apply(plainD) == false)
        #expect(controller.lastError != nil)
    }

    @Test func applyNilSucceeds() {
        let controller = SeekHotKeyController(onTrigger: {})
        #expect(controller.apply(nil) == true)
        #expect(controller.lastError == nil)
    }
}
