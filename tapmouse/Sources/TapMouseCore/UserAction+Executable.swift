import AppzHotKey
import Foundation

public extension UserAction {
    func executable(catalog: ActionRegistry = ActionLibrary.shared) -> ActionExecutable? {
        switch self {
        case let .catalogAction(actionId):
            catalog.action(for: actionId)
        case let .customShortcut(shortcut):
            CustomShortcutAction(shortcut: shortcut)
        case let .openApp(bundleIdentifier, displayName):
            OpenAppAction(bundleIdentifier: bundleIdentifier, displayName: displayName)
        case let .openURL(url):
            OpenURLAction(url: url)
        case let .shellCommand(command):
            ShellCommandAction(command: command)
        case .noAction:
            NoAction()
        }
    }
}

public struct CustomShortcutAction: ActionExecutable {
    public let definition: ActionDefinition
    public let shortcut: AppzShortcut

    public init(shortcut: AppzShortcut) {
        self.shortcut = shortcut
        definition = ActionDefinition(
            id: "custom_shortcut_\(shortcut.keyCode)",
            name: "Custom Shortcut",
            category: .common,
            kind: .shortcut,
            defaultShortcut: shortcut,
            detail: "Execute a custom keyboard shortcut.",
            requiresAccessibility: true
        )
    }

    public func execute(with context: ActionContext) -> Bool {
        context.runShortcut(shortcut)
        return true
    }
}

public struct OpenAppAction: ActionExecutable {
    public let definition: ActionDefinition
    public let bundleIdentifier: String

    public init(bundleIdentifier: String, displayName: String) {
        self.bundleIdentifier = bundleIdentifier
        definition = ActionDefinition(
            id: "open_app_\(bundleIdentifier)",
            name: "Open \(displayName)",
            category: .app,
            kind: .openApp,
            defaultShortcut: nil,
            detail: "Open application \(displayName).",
            requiresAccessibility: false
        )
    }

    public func execute(with context: ActionContext) -> Bool {
        context.openApp(bundleIdentifier: bundleIdentifier)
        return true
    }
}

public struct OpenURLAction: ActionExecutable {
    public let definition: ActionDefinition
    public let url: String

    public init(url: String) {
        self.url = url
        definition = ActionDefinition(
            id: "open_url",
            name: "Open URL",
            category: .app,
            kind: .openURL,
            defaultShortcut: nil,
            detail: "Open URL \(url)",
            requiresAccessibility: false
        )
    }

    public func execute(with context: ActionContext) -> Bool {
        context.openURL(url)
        return true
    }
}

public struct ShellCommandAction: ActionExecutable {
    public let definition: ActionDefinition
    public let command: String

    public init(command: String) {
        self.command = command
        definition = ActionDefinition(
            id: "shell_command",
            name: "Run Script",
            category: .script,
            kind: .shellCommand,
            defaultShortcut: nil,
            detail: "Run a shell script.",
            requiresAccessibility: false
        )
    }

    public func execute(with context: ActionContext) -> Bool {
        context.runShellCommand(command)
        return true
    }
}

public struct NoAction: ActionExecutable {
    public let definition: ActionDefinition

    public init() {
        definition = ActionDefinition(
            id: "no_action",
            name: "No Action",
            category: .common,
            kind: .noAction,
            defaultShortcut: nil,
            detail: nil,
            requiresAccessibility: false
        )
    }

    public func execute(with _: ActionContext) -> Bool {
        true
    }
}
