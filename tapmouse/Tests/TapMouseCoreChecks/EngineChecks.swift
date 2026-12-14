import AppzHotKey
import Foundation
import TapMouseCore

func checkDisabledPrimaryPassesThrough() {
    var settings = HoldComboSettings.default
    settings.setLayerEnabled(false, for: .button3)

    let engine = MappingEngine()
    let decision = engine.handle(.buttonDown(.button3), settings: settings)

    expectEqual(decision, .passThrough)
    expectEqual(engine.activePrimaryButton, nil)
}

func checkDisabledSecondaryMappingPassesThrough() {
    var settings = HoldComboSettings.default
    let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: VirtualKeyCode.ansiW, keyLabel: "W")
    settings.upsertMapping(primaryButton: .button3, secondary: .button(.button4), enabled: false, shortcut: shortcut)

    let engine = MappingEngine()
    expectEqual(engine.handle(.buttonDown(.button3), settings: settings), .passThrough)
    expectEqual(engine.handle(.buttonDown(.button4), settings: settings), .passThrough)
    precondition(engine.executedActions.isEmpty)
}

func checkActiveComboExecutesShortcutAndBlocksOriginalInput() {
    var settings = HoldComboSettings.default
    let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: VirtualKeyCode.ansiW, keyLabel: "W")
    settings.upsertMapping(primaryButton: .button3, secondary: .button(.button4), enabled: true, shortcut: shortcut)

    let engine = MappingEngine()
    expectEqual(engine.handle(.buttonDown(.button3), settings: settings), .passThrough)

    let decision = engine.handle(.buttonDown(.button4), settings: settings)

    expectEqual(decision, .executeAction(.customShortcut(shortcut), blockOriginalInput: true))
    expectEqual(decision.shouldBlockOriginalInput, true)
    expectEqual(engine.executedActions, [.customShortcut(shortcut)])
}

func checkComboCanRepeatWhilePrimaryIsHeld() {
    var settings = HoldComboSettings.default
    let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: VirtualKeyCode.ansiW, keyLabel: "W")
    settings.upsertMapping(primaryButton: .button3, secondary: .button(.button4), enabled: true, shortcut: shortcut)

    let engine = MappingEngine()
    expectEqual(engine.handle(.buttonDown(.button3), settings: settings), .passThrough)

    expectEqual(
        engine.handle(.buttonDown(.button4), settings: settings),
        .executeAction(.customShortcut(shortcut), blockOriginalInput: true)
    )
    expectEqual(
        engine.handle(.buttonUp(.button4), settings: settings),
        .consumeButtonAction(blockOriginalInput: true)
    )
    expectEqual(
        engine.handle(.buttonDown(.button4), settings: settings),
        .executeAction(.customShortcut(shortcut), blockOriginalInput: true)
    )
    expectEqual(engine.executedActions, [.customShortcut(shortcut), .customShortcut(shortcut)])
    expectEqual(engine.activePrimaryButton, .button3)
}

func checkSecondaryComboDoesNotEndHeldComboLayer() {
    var settings = HoldComboSettings.default
    let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: VirtualKeyCode.ansiW, keyLabel: "W")
    let spotlight = AppzShortcut.tapMouse(modifiers: [.command], keyCode: VirtualKeyCode.space, keyLabel: "Space")
    settings.upsertMapping(primaryButton: .button3, secondary: .button(.button4), enabled: true, shortcut: shortcut)
    settings.upsertMapping(primaryButton: .button3, secondary: .button(.middle), enabled: true, shortcut: spotlight)

    let engine = MappingEngine()
    expectEqual(engine.handle(.buttonDown(.button3), settings: settings), .passThrough)
    expectEqual(
        engine.handle(.buttonDown(.middle), settings: settings),
        .executeAction(.customShortcut(spotlight), blockOriginalInput: true)
    )
    expectEqual(
        engine.handle(.buttonUp(.middle), settings: settings),
        .consumeButtonAction(blockOriginalInput: true)
    )
    expectEqual(engine.activePrimaryButton, .button3)
    expectEqual(
        engine.handle(.buttonDown(.button4), settings: settings),
        .executeAction(.customShortcut(shortcut), blockOriginalInput: true)
    )
    expectEqual(engine.executedActions, [.customShortcut(spotlight), .customShortcut(shortcut)])
}

func checkUnmappedSecondaryKeepsHeldComboLayerActive() {
    var settings = HoldComboSettings.default
    let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: VirtualKeyCode.ansiW, keyLabel: "W")
    settings.upsertMapping(primaryButton: .button3, secondary: .button(.button4), enabled: true, shortcut: shortcut)

    let engine = MappingEngine()
    expectEqual(engine.handle(.buttonDown(.button3), settings: settings), .passThrough)
    expectEqual(engine.handle(.buttonDown(.middle), settings: settings), .passThrough)
    expectEqual(engine.activePrimaryButton, .button3)
    expectEqual(
        engine.handle(.buttonDown(.button4), settings: settings),
        .executeAction(.customShortcut(shortcut), blockOriginalInput: true)
    )
    expectEqual(engine.executedActions, [.customShortcut(shortcut)])
}

func checkBlockOriginalCanBeDisabled() {
    var settings = HoldComboSettings.default
    settings.blockOriginalSecondaryInput = false
    let shortcut = AppzShortcut.tapMouse(modifiers: [.control], keyCode: VirtualKeyCode.tab, keyLabel: "Tab")
    settings.upsertMapping(primaryButton: .button3, secondary: .scroll(.up), enabled: true, shortcut: shortcut)

    let engine = MappingEngine()
    _ = engine.handle(.buttonDown(.button3), settings: settings)

    let decision = engine.handle(.scroll(.up), settings: settings)

    expectEqual(decision, .executeAction(.customShortcut(shortcut), blockOriginalInput: false))
    expectEqual(decision.shouldBlockOriginalInput, false)
}

func checkUnblockedButtonComboStillConsumesButtonAction() {
    var settings = HoldComboSettings.default
    settings.blockOriginalSecondaryInput = false
    let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: VirtualKeyCode.ansiW, keyLabel: "W")
    settings.upsertMapping(primaryButton: .button3, secondary: .button(.button4), enabled: true, shortcut: shortcut)

    let engine = MappingEngine()
    expectEqual(engine.handle(.buttonDown(.button3), settings: settings), .passThrough)
    let decision = engine.handle(.buttonDown(.button4), settings: settings)

    expectEqual(decision, .executeAction(.customShortcut(shortcut), blockOriginalInput: false))
    expectEqual(
        engine.handle(.buttonUp(.button4), settings: settings),
        .consumeButtonAction(blockOriginalInput: false)
    )
}

func checkCatalogActionCanDriveCombo() {
    var settings = HoldComboSettings.default
    settings.upsertMapping(
        primaryButton: .button3,
        secondary: .scroll(.down),
        enabled: true,
        action: .catalogAction(actionId: "previous_tab")
    )

    let engine = MappingEngine()
    _ = engine.handle(.buttonDown(.button3), settings: settings)
    let decision = engine.handle(.scroll(.down), settings: settings)

    expectEqual(
        decision,
        .executeAction(.catalogAction(actionId: "previous_tab"), blockOriginalInput: true)
    )
    expectEqual(
        ActionLibrary.definition(for: "previous_tab")?.defaultShortcut?.displayString,
        "⌃⇧ Tab"
    )
}

/// I12: DOWN tới app thì dragged/UP phải tới (không dính chuột); DOWN bị nuốt thì dragged/UP phải nuốt.
func checkPressLedgerNeverLeavesHalfAPress() {
    var ledger = PressLedger()
    _ = ledger.resolve(.down, button: .button3, fsmPasses: true)
    expectEqual(ledger.resolve(.dragged, button: .button3, fsmPasses: false), .forcePass)
    expectEqual(ledger.resolve(.up, button: .button3, fsmPasses: false), .forcePass)

    _ = ledger.resolve(.down, button: .left, fsmPasses: false)
    expectEqual(ledger.resolve(.dragged, button: .left, fsmPasses: true), .forceSwallow)
    expectEqual(ledger.resolve(.up, button: .left, fsmPasses: true), .forceSwallow)

    expectEqual(ledger.resolve(.up, button: .middle, fsmPasses: false), .keep)
}

func runEngineChecks() {
    checkDisabledPrimaryPassesThrough()
    checkDisabledSecondaryMappingPassesThrough()
    checkActiveComboExecutesShortcutAndBlocksOriginalInput()
    checkComboCanRepeatWhilePrimaryIsHeld()
    checkSecondaryComboDoesNotEndHeldComboLayer()
    checkUnmappedSecondaryKeepsHeldComboLayerActive()
    checkBlockOriginalCanBeDisabled()
    checkUnblockedButtonComboStillConsumesButtonAction()
    checkCatalogActionCanDriveCombo()
    checkPressLedgerNeverLeavesHalfAPress()
}
