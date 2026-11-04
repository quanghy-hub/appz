import Foundation
import TapMouseCore

func checkDefaultButtonActionsAreAvailableButUnassigned() {
    let settings = ButtonActionSettings.default

    expectEqual(settings.timing.doubleClickWindowMS, 320)
    expectEqual(settings.timing.minimumDoubleClickIntervalMS, 80)
    expectEqual(settings.timing.longHoldDelayMS, 500)
    for button in MouseButton.allCases {
        let profile = settings.profile(for: button)
        precondition(profile != nil)
        for trigger in ButtonTrigger.allCases {
            let mapping = profile?.mapping(for: trigger)
            precondition(mapping != nil)
            expectEqual(mapping?.enabled, false)
            expectEqual(mapping?.shortcut, nil)
            expectEqual(mapping?.action, nil)
        }
    }
}

func checkLookupCatalogActionIsExecutable() {
    let action = UserAction.catalogAction(actionId: "lookup")
    expectEqual(action.shortcut()?.modifiers, [.command, .control])
    expectEqual(action.shortcut()?.keyCode, VirtualKeyCode.ansiD)
    precondition(action.displayString().contains("Cmd + Ctrl + D"))
}

func checkSystemRescueShortcutsAreAvailable() {
    let forceQuit = UserAction.catalogAction(actionId: "force_quit_apps")
    expectEqual(forceQuit.shortcut()?.modifiers, [.command, .option])
    expectEqual(forceQuit.shortcut()?.keyCode, VirtualKeyCode.escape)
    precondition(forceQuit.displayString().contains("Cmd + Option + Esc"))

    let screenshots = UserAction.catalogAction(actionId: "screenshot_options")
    expectEqual(screenshots.shortcut()?.modifiers, [.command, .shift])
    expectEqual(screenshots.shortcut()?.keyCode, VirtualKeyCode.ansi5)
    precondition(screenshots.displayString().contains("Cmd + Shift + 5"))

    let accessibility = UserAction.catalogAction(actionId: "accessibility_shortcuts")
    expectEqual(accessibility.shortcut()?.modifiers, [.command, .option])
    expectEqual(accessibility.shortcut()?.keyCode, VirtualKeyCode.f5)
    precondition(accessibility.displayString().contains("Cmd + Option + F5"))
}

func checkArrowNavigationShortcutsIncludeFunction() throws {
    let arrowActionIDs = [
        "mission_control": "Ctrl + Fn + Up",
        "app_expose": "Ctrl + Fn + Down",
        "switch_space_left": "Ctrl + Fn + Left",
        "switch_space_right": "Ctrl + Fn + Right",
        "scroll_top": "Cmd + Fn + Up",
        "scroll_bottom": "Cmd + Fn + Down"
    ]

    for (actionID, displayString) in arrowActionIDs {
        let shortcut = ActionLibrary.definition(id: actionID)?.defaultShortcut
        expectEqual(shortcut?.modifiers.contains(.function), true)
        expectEqual(shortcut?.displayString, displayString)
    }

    let legacyData = Data("""
    {
      "modifiers": ["control"],
      "keyCode": \(VirtualKeyCode.upArrow),
      "keyLabel": "Up"
    }
    """.utf8)
    let legacyShortcut = try JSONDecoder().decode(KeyboardShortcut.self, from: legacyData)
    expectEqual(legacyShortcut.modifiers, [.control, .function])
    expectEqual(legacyShortcut.displayString, "Ctrl + Fn + Up")

    let recordedShortcut = KeyboardShortcut(modifiers: [.control], keyCode: VirtualKeyCode.leftArrow, keyLabel: "Left")
    expectEqual(recordedShortcut.modifiers, [.control, .function])
    expectEqual(recordedShortcut.displayString, "Ctrl + Fn + Left")
}

func checkWindowArrangeAndResizeActionsAreAvailable() {
    let actionIDs = [
        "window_left_half",
        "window_right_half",
        "window_top_half",
        "window_bottom_half",
        "window_maximize",
        "window_center",
        "window_resize_larger",
        "window_resize_smaller"
    ]

    for actionID in actionIDs {
        let definition = ActionLibrary.definition(id: actionID)
        expectEqual(definition?.category, .windowControl)
        expectEqual(definition?.kind, .systemControl)
        expectEqual(UserAction.catalogAction(actionId: actionID).isExecutable, true)
    }
}

func checkHorizontalScrollActionsAreAvailable() {
    let scrollLeft = ActionLibrary.definition(id: "scroll_left")
    let scrollRight = ActionLibrary.definition(id: "scroll_right")

    expectEqual(scrollLeft?.name, "Scroll Left")
    expectEqual(scrollRight?.name, "Scroll Right")
    expectEqual(scrollLeft?.category, .navigation)
    expectEqual(scrollRight?.category, .navigation)
    expectEqual(scrollLeft?.kind, .systemControl)
    expectEqual(scrollRight?.kind, .systemControl)
    expectEqual(UserAction.catalogAction(actionId: "scroll_left").isExecutable, true)
    expectEqual(UserAction.catalogAction(actionId: "scroll_right").isExecutable, true)
}

func runButtonActionChecks() throws {
    checkDefaultButtonActionsAreAvailableButUnassigned()
    checkLookupCatalogActionIsExecutable()
    checkSystemRescueShortcutsAreAvailable()
    try checkArrowNavigationShortcutsIncludeFunction()
    checkWindowArrangeAndResizeActionsAreAvailable()
    checkHorizontalScrollActionsAreAvailable()
}
