import AppzHotKey
import Foundation

public enum ActionCategory: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case common = "Common"
    case tabs = "Browser / Tabs"
    case macOSGestures = "macOS Gestures"
    case windowControl = "Window Control"
    case system = "System"
    case media = "Media"
    case app = "App"
    case script = "Script"
    case navigation = "Navigation"

    public var id: String {
        rawValue
    }
}

public enum ActionKind: String, Codable, Hashable, Sendable {
    case shortcut
    case systemControl
    case openApp
    case openURL
    case shellCommand
    case noAction
}

public struct ActionDefinition: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var category: ActionCategory
    public var kind: ActionKind
    public var defaultShortcut: AppzShortcut?
    public var detail: String?
    public var requiresAccessibility: Bool

    public init(
        id: String,
        name: String,
        category: ActionCategory,
        kind: ActionKind = .shortcut,
        defaultShortcut: AppzShortcut? = nil,
        detail: String? = nil,
        requiresAccessibility: Bool = true
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.kind = kind
        self.defaultShortcut = defaultShortcut
        self.detail = detail
        self.requiresAccessibility = requiresAccessibility
    }

    public var displayString: String {
        if let defaultShortcut {
            return "\(name) - \(defaultShortcut.displayString)"
        }
        return name
    }
}

public enum UserAction: Codable, Hashable, Sendable {
    case catalogAction(actionId: String)
    case customShortcut(AppzShortcut)
    case openApp(bundleIdentifier: String, displayName: String)
    case openURL(String)
    case shellCommand(String)
    case noAction

    private enum CodingKeys: String, CodingKey {
        case kind
        case actionId
        case shortcut
        case bundleIdentifier
        case displayName
        case url
        case command
    }

    private enum Kind: String, Codable {
        case catalogAction
        case customShortcut
        case openApp
        case openURL
        case shellCommand
        case noAction
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .kind)
        switch kind {
        case .catalogAction:
            self = try .catalogAction(actionId: container.decode(String.self, forKey: .actionId))
        case .customShortcut:
            self = try .customShortcut(container.decode(AppzShortcut.self, forKey: .shortcut).arrowNormalized)
        case .openApp:
            self = try .openApp(
                bundleIdentifier: container.decode(String.self, forKey: .bundleIdentifier),
                displayName: container.decode(String.self, forKey: .displayName)
            )
        case .openURL:
            self = try .openURL(container.decode(String.self, forKey: .url))
        case .shellCommand:
            self = try .shellCommand(container.decode(String.self, forKey: .command))
        case .noAction:
            self = .noAction
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .catalogAction(actionId):
            try container.encode(Kind.catalogAction, forKey: .kind)
            try container.encode(actionId, forKey: .actionId)
        case let .customShortcut(shortcut):
            try container.encode(Kind.customShortcut, forKey: .kind)
            try container.encode(shortcut, forKey: .shortcut)
        case let .openApp(bundleIdentifier, displayName):
            try container.encode(Kind.openApp, forKey: .kind)
            try container.encode(bundleIdentifier, forKey: .bundleIdentifier)
            try container.encode(displayName, forKey: .displayName)
        case let .openURL(url):
            try container.encode(Kind.openURL, forKey: .kind)
            try container.encode(url, forKey: .url)
        case let .shellCommand(command):
            try container.encode(Kind.shellCommand, forKey: .kind)
            try container.encode(command, forKey: .command)
        case .noAction:
            try container.encode(Kind.noAction, forKey: .kind)
        }
    }

    public var isExecutable: Bool {
        switch self {
        case .catalogAction, .customShortcut, .openApp, .openURL:
            true
        case let .shellCommand(command):
            !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .noAction:
            false
        }
    }

    public func displayString(catalog _: [ActionDefinition]? = nil) -> String {
        switch self {
        case let .catalogAction(actionId):
            ActionLibrary.shared.definition(for: actionId)?.displayString ?? actionId
        case let .customShortcut(shortcut):
            "Custom - \(shortcut.displayString)"
        case let .openApp(_, displayName):
            "Open App - \(displayName)"
        case let .openURL(url):
            "Open URL - \(url)"
        case .shellCommand:
            "Run Script"
        case .noAction:
            "No Action"
        }
    }

    public func shortcut(catalog _: [ActionDefinition]? = nil) -> AppzShortcut? {
        switch self {
        case let .catalogAction(actionId):
            ActionLibrary.shared.definition(for: actionId)?.defaultShortcut
        case let .customShortcut(shortcut):
            shortcut
        case .openApp, .openURL, .shellCommand, .noAction:
            nil
        }
    }
}

/// The ActionRegistry is defined in ActionRegistry.swift
/// We will rename ActionRegistry to ActionLibrary there, or just keep ActionRegistry as the name and alias ActionLibrary.
/// For compatibility, we can define ActionLibrary as a typealias to ActionRegistry:
public typealias ActionLibrary = ActionRegistry
