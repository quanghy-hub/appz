import AppzHotKey
import Foundation
import TapMouseCore

func checkDefaultHoldComboSettingsAreSafe() {
    let settings = HoldComboSettings.default

    expectEqual(settings.layer(for: .button3)?.enabled, true)
    expectEqual(settings.layer(for: .button4)?.enabled, true)
    expectEqual(settings.layer(for: .left)?.enabled, false)
    expectEqual(settings.layer(for: .right)?.enabled, false)
    expectEqual(settings.layer(for: .middle)?.enabled, false)
    expectEqual(settings.blockOriginalSecondaryInput, true)

    let mappings = settings.layers.flatMap(\.secondaryMappings)
    precondition(mappings.allSatisfy { $0.shortcut == nil && $0.action == nil })
    for mapping in mappings {
        expectEqual(mapping.shortcut, nil)
        expectEqual(mapping.action, nil)
    }
    precondition(!ActionCatalog.primaryButtons.contains(.left))
}

func checkLeftButtonCannotBecomeComboPrimary() throws {
    var settings = HoldComboSettings.default
    settings.setLayerEnabled(true, for: .left)
    expectEqual(settings.layer(for: .left)?.enabled, false)

    let data = Data("""
    {
      "layers": [
        { "primaryButton": 0, "enabled": true, "secondaryMappings": [] }
      ]
    }
    """.utf8)
    let decoded = try JSONDecoder().decode(HoldComboSettings.self, from: data)
    expectEqual(decoded.layer(for: .left)?.enabled, false)
}

func checkSecondaryCatalogHidesPrimaryButton() {
    let inputs = SecondaryInputCatalog.allInputs(excluding: .button3)

    precondition(!inputs.contains(.button(.button3)))
    precondition(inputs.contains(.button(.button4)))
    precondition(inputs.contains(.scroll(.up)))
    precondition(inputs.contains(.scroll(.down)))
}

func checkMappingLookupFindsButtonAndScrollMappings() {
    var settings = HoldComboSettings.default
    let close = AppzShortcut.tapMouse(modifiers: [.command], keyCode: VirtualKeyCode.ansiW, keyLabel: "W")
    let nextTab = AppzShortcut.tapMouse(modifiers: [.control], keyCode: VirtualKeyCode.tab, keyLabel: "Tab")

    settings.upsertMapping(primaryButton: .button3, secondary: .button(.button4), enabled: true, shortcut: close)
    settings.upsertMapping(primaryButton: .button3, secondary: .scroll(.up), enabled: true, shortcut: nextTab)

    expectEqual(
        settings.mapping(primaryButton: .button3, secondary: .button(.button4))?.effectiveAction,
        .customShortcut(close)
    )
    expectEqual(
        settings.mapping(primaryButton: .button3, secondary: .scroll(.up))?.effectiveAction,
        .customShortcut(nextTab)
    )
}

func runHoldComboChecks() throws {
    checkDefaultHoldComboSettingsAreSafe()
    try checkLeftButtonCannotBecomeComboPrimary()
    checkSecondaryCatalogHidesPrimaryButton()
    checkMappingLookupFindsButtonAndScrollMappings()
}
