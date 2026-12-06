import AppzHotKey
import Foundation

public struct AppleScriptAction: ActionExecutable {
    public let definition: ActionDefinition
    private let script: String?
    private let systemKeystroke: (keyCode: Int, modifiers: [String])?

    public init(
        id: String,
        name: String,
        category: ActionCategory,
        defaultShortcut: AppzShortcut? = nil,
        detail: String? = nil,
        script: String? = nil,
        systemKeystroke: (keyCode: Int, modifiers: [String])? = nil
    ) {
        let computedShortcut = defaultShortcut ?? systemKeystroke.map { stroke -> AppzShortcut in
            var mods: [AppzKeyModifier] = []
            for m in stroke.modifiers {
                if m.contains("command") {
                    mods.append(.command)
                }
                if m.contains("option") {
                    mods.append(.option)
                }
                if m.contains("control") {
                    mods.append(.control)
                }
                if m.contains("shift") {
                    mods.append(.shift)
                }
            }
            let label = switch stroke.keyCode {
            case 53: "Esc"
            default: "\(stroke.keyCode)"
            }
            return AppzShortcut.tapMouse(modifiers: mods, keyCode: UInt16(stroke.keyCode), keyLabel: label)
        }
        definition = ActionDefinition(
            id: id,
            name: name,
            category: category,
            kind: .systemControl,
            defaultShortcut: computedShortcut,
            detail: detail,
            requiresAccessibility: true
        )
        self.script = script
        self.systemKeystroke = systemKeystroke
    }

    public func execute(with context: ActionContext) -> Bool {
        if let script {
            context.runAppleScript(script, label: definition.name)
            return true
        } else if let keystroke = systemKeystroke {
            context.runAppleScriptSystemKeystroke(keyCode: keystroke.keyCode, modifiers: keystroke.modifiers, label: definition.name)
            return true
        }
        return false
    }
}

public struct OpenSystemAppAction: ActionExecutable {
    public let definition: ActionDefinition
    private let appPath: String

    public init(
        id: String,
        name: String,
        category: ActionCategory,
        detail: String? = nil,
        defaultShortcut: AppzShortcut? = nil,
        appPath: String
    ) {
        definition = ActionDefinition(
            id: id,
            name: name,
            category: category,
            kind: .systemControl,
            defaultShortcut: defaultShortcut,
            detail: detail,
            requiresAccessibility: false
        )
        self.appPath = appPath
    }

    public func execute(with context: ActionContext) -> Bool {
        context.openSystemApplication(path: appPath, label: definition.name)
        return true
    }
}

public struct ShellScriptAction: ActionExecutable {
    public let definition: ActionDefinition
    private let command: String

    public init(
        id: String,
        name: String,
        category: ActionCategory,
        detail: String? = nil,
        command: String
    ) {
        definition = ActionDefinition(
            id: id,
            name: name,
            category: category,
            kind: .systemControl,
            defaultShortcut: nil,
            detail: detail,
            requiresAccessibility: false
        )
        self.command = command
    }

    public func execute(with context: ActionContext) -> Bool {
        context.runShellCommand(command)
        return true
    }
}

public let defaultSystemControlActions: [any ActionExecutable] = [
    // AppleScript Actions
    AppleScriptAction(id: "force_quit_apps", name: "Force Quit Apps", category: .system, systemKeystroke: (53, ["command down", "option down"])),
    AppleScriptAction(
        id: "toggle_dark_light_mode",
        name: "Toggle Dark/Light Mode",
        category: .system,
        detail: "Switch between macOS Light and Dark appearance.",
        script: "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"
    ),
    AppleScriptAction(
        id: "empty_trash",
        name: "Empty Trash",
        category: .system,
        detail: "Empty the macOS Finder Trash.",
        script: "tell application \"Finder\" to empty trash"
    ),
    AppleScriptAction(
        id: "show_notification_center",
        name: "Show Notification Center",
        category: .macOSGestures,
        detail: "Toggle the macOS Notification Center.",
        script: """
        tell application "System Events" to tell process "ControlCenter"
            try
                click menu bar item "Notification Center" of menu bar 1
            on error
                try
                    click (first menu bar item of menu bar 2 whose description is "Notification Center")
                on error
                    try
                        click (first menu bar item of menu bar 1 whose description contains "Clock" or description contains "Notification Center")
                    on error
                        try
                            click menu bar item "Clock" of menu bar 1
                        end try
                    end try
                end try
            end try
        end tell
        """
    ),
    AppleScriptAction(
        id: "show_control_center",
        name: "Show Control Center",
        category: .macOSGestures,
        detail: "Toggle the macOS Control Center.",
        script: """
        tell application "System Events" to tell process "ControlCenter"
            try
                click menu bar item "Control Center" of menu bar 1
            on error
                try
                    click (first menu bar item of menu bar 1 whose description is "Control Center")
                end try
            end try
        end tell
        """
    ),
    AppleScriptAction(
        id: "sleep_mac",
        name: "Sleep Mac",
        category: .system,
        detail: "Put your Mac to sleep immediately.",
        script: "tell application \"Finder\" to sleep"
    ),
    AppleScriptAction(
        id: "start_screen_saver",
        name: "Start Screen Saver",
        category: .system,
        detail: "Start the default macOS screen saver.",
        script: "tell application \"System Events\" to start current screen saver"
    ),
    AppleScriptAction(
        id: "toggle_dock_autohide",
        name: "Toggle Dock Autohide",
        category: .system,
        detail: "Toggle whether the macOS Dock automatically hides and shows.",
        script: "tell application \"System Events\" to set the autohide of the dock preferences to not (the autohide of the dock preferences)"
    ),

    // Open App Actions
    OpenSystemAppAction(
        id: "screenshot_options",
        name: "Screenshot Options",
        category: .system,
        defaultShortcut: AppzShortcut.tapMouse(modifiers: [.shift, .command], keyCode: 23, keyLabel: "5"),
        appPath: "/System/Applications/Utilities/Screenshot.app"
    ),
    OpenSystemAppAction(id: "launchpad", name: "Launchpad", category: .macOSGestures, appPath: "/System/Applications/Launchpad.app"),
    OpenSystemAppAction(
        id: "siri",
        name: "Siri",
        category: .system,
        detail: "Activate Siri voice assistant.",
        appPath: "/System/Applications/Siri.app"
    ),

    // Shell script Actions
    ShellScriptAction(
        id: "turn_off_display",
        name: "Turn Off Display",
        category: .system,
        detail: "Turn off the display immediately without sleeping the Mac.",
        command: "pmset displaysleepnow"
    )
]
