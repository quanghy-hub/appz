import AppzHotKey
import Foundation

public struct PredefinedShortcutAction: ActionExecutable {
    public let definition: ActionDefinition
    private let shortcut: AppzShortcut

    public init(
        id: String,
        name: String,
        category: ActionCategory,
        modifiers: [AppzKeyModifier],
        keyCode: UInt16,
        keyLabel: String,
        detail: String? = nil,
        kind: ActionKind = .shortcut
    ) {
        let sc = AppzShortcut.tapMouse(modifiers: modifiers, keyCode: keyCode, keyLabel: keyLabel)
        definition = ActionDefinition(
            id: id,
            name: name,
            category: category,
            kind: kind,
            defaultShortcut: sc,
            detail: detail,
            requiresAccessibility: true
        )
        shortcut = sc
    }

    public func execute(with context: ActionContext) -> Bool {
        context.runShortcut(shortcut)
        return true
    }
}

public let defaultKeyboardShortcutActions: [any ActionExecutable] = [
    PredefinedShortcutAction(id: "back", name: "Back", category: .common, modifiers: [.command], keyCode: 33, keyLabel: "["),
    PredefinedShortcutAction(id: "forward", name: "Forward", category: .common, modifiers: [.command], keyCode: 30, keyLabel: "]"),
    PredefinedShortcutAction(id: "copy", name: "Copy", category: .common, modifiers: [.command], keyCode: 8, keyLabel: "C"),
    PredefinedShortcutAction(id: "paste", name: "Paste", category: .common, modifiers: [.command], keyCode: 9, keyLabel: "V"),
    PredefinedShortcutAction(id: "cut", name: "Cut", category: .common, modifiers: [.command], keyCode: 7, keyLabel: "X"),
    PredefinedShortcutAction(id: "undo", name: "Undo", category: .common, modifiers: [.command], keyCode: 6, keyLabel: "Z"),
    PredefinedShortcutAction(id: "redo", name: "Redo", category: .common, modifiers: [.command, .shift], keyCode: 6, keyLabel: "Z"),
    PredefinedShortcutAction(id: "select_all", name: "Select All", category: .common, modifiers: [.command], keyCode: 0, keyLabel: "A"),
    PredefinedShortcutAction(id: "find", name: "Find", category: .common, modifiers: [.command], keyCode: 3, keyLabel: "F"),
    PredefinedShortcutAction(id: "save", name: "Save", category: .common, modifiers: [.command], keyCode: 1, keyLabel: "S"),
    PredefinedShortcutAction(id: "print", name: "Print", category: .common, modifiers: [.command], keyCode: 35, keyLabel: "P"),

    // Tabs
    PredefinedShortcutAction(id: "new_tab", name: "New Tab", category: .tabs, modifiers: [.command], keyCode: 17, keyLabel: "T"),
    PredefinedShortcutAction(id: "close_tab", name: "Close Tab", category: .tabs, modifiers: [.command], keyCode: 13, keyLabel: "W"),
    PredefinedShortcutAction(
        id: "reopen_closed_tab",
        name: "Reopen Closed Tab",
        category: .tabs,
        modifiers: [.command, .shift],
        keyCode: 17,
        keyLabel: "T"
    ),
    PredefinedShortcutAction(id: "next_tab", name: "Next Tab", category: .tabs, modifiers: [.control], keyCode: 48, keyLabel: "Tab"),
    PredefinedShortcutAction(id: "previous_tab", name: "Previous Tab", category: .tabs, modifiers: [.control, .shift], keyCode: 48, keyLabel: "Tab"),
    PredefinedShortcutAction(id: "reload", name: "Reload", category: .tabs, modifiers: [.command], keyCode: 15, keyLabel: "R"),
    PredefinedShortcutAction(id: "hard_reload", name: "Hard Reload", category: .tabs, modifiers: [.command, .shift], keyCode: 15, keyLabel: "R"),
    PredefinedShortcutAction(id: "focus_address_bar", name: "Focus Address Bar", category: .tabs, modifiers: [.command], keyCode: 37, keyLabel: "L"),
    PredefinedShortcutAction(
        id: "open_downloads",
        name: "Open Downloads",
        category: .tabs,
        modifiers: [.command, .option],
        keyCode: 37,
        keyLabel: "L"
    ),
    PredefinedShortcutAction(id: "bookmark_page", name: "Bookmark Page", category: .tabs, modifiers: [.command], keyCode: 2, keyLabel: "D"),
    PredefinedShortcutAction(id: "show_history", name: "Show History", category: .tabs, modifiers: [.command], keyCode: 16, keyLabel: "Y"),

    // Gestures
    PredefinedShortcutAction(
        id: "mission_control",
        name: "Mission Control",
        category: .macOSGestures,
        modifiers: [.control, .function],
        keyCode: 126,
        keyLabel: "Up"
    ),
    PredefinedShortcutAction(
        id: "app_expose",
        name: "App Expose",
        category: .macOSGestures,
        modifiers: [.control, .function],
        keyCode: 125,
        keyLabel: "Down"
    ),
    PredefinedShortcutAction(
        id: "show_desktop",
        name: "Show Desktop",
        category: .macOSGestures,
        modifiers: [.function],
        keyCode: 103,
        keyLabel: "F11"
    ),
    PredefinedShortcutAction(
        id: "lookup",
        name: "Look Up",
        category: .macOSGestures,
        modifiers: [.control, .command],
        keyCode: 2,
        keyLabel: "D",
        detail: "Run macOS Look Up for the word under the pointer or current selection.",
        kind: .systemControl
    ),
    PredefinedShortcutAction(id: "spotlight", name: "Spotlight", category: .macOSGestures, modifiers: [.command], keyCode: 49, keyLabel: "Space"),
    PredefinedShortcutAction(
        id: "switch_space_left",
        name: "Switch Space Left",
        category: .macOSGestures,
        modifiers: [.control, .function],
        keyCode: 123,
        keyLabel: "Left"
    ),
    PredefinedShortcutAction(
        id: "switch_space_right",
        name: "Switch Space Right",
        category: .macOSGestures,
        modifiers: [.control, .function],
        keyCode: 124,
        keyLabel: "Right"
    ),

    // System
    PredefinedShortcutAction(id: "lock_screen", name: "Lock Screen", category: .system, modifiers: [.control, .command], keyCode: 12, keyLabel: "Q"),
    PredefinedShortcutAction(
        id: "accessibility_shortcuts",
        name: "Accessibility Shortcuts",
        category: .system,
        modifiers: [.option, .command],
        keyCode: 96,
        keyLabel: "F5"
    )
]
