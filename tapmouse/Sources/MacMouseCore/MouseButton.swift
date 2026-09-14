import Foundation

public enum MouseButton: Int, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case left = 0
    case right = 1
    case middle = 2
    case button3 = 3
    case button4 = 4

    public var id: Int {
        rawValue
    }

    public var displayName: String {
        TapMouseStrings.MouseButtons.displayName(self)
    }

    public var shortName: String {
        TapMouseStrings.MouseButtons.shortName(self)
    }

    public var needsPrimaryWarning: Bool {
        self == .left || self == .right
    }

    public var canBeHoldComboPrimary: Bool {
        self != .left
    }
}

public enum ScrollDirection: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case up
    case down

    public var id: String {
        rawValue
    }

    public var displayName: String {
        TapMouseStrings.ScrollDirections.displayName(self)
    }
}

public enum SecondaryInput: Hashable, Identifiable, Sendable {
    case button(MouseButton)
    case scroll(ScrollDirection)

    public var id: String {
        switch self {
        case let .button(button):
            "button-\(button.rawValue)"
        case let .scroll(direction):
            "scroll-\(direction.rawValue)"
        }
    }

    public var displayName: String {
        switch self {
        case let .button(button):
            button.displayName
        case let .scroll(direction):
            direction.displayName
        }
    }
}

extension SecondaryInput: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case button
        case direction
    }

    private enum InputType: String, Codable {
        case button
        case scroll
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(InputType.self, forKey: .type)
        switch type {
        case .button:
            self = try .button(container.decode(MouseButton.self, forKey: .button))
        case .scroll:
            self = try .scroll(container.decode(ScrollDirection.self, forKey: .direction))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .button(button):
            try container.encode(InputType.button, forKey: .type)
            try container.encode(button, forKey: .button)
        case let .scroll(direction):
            try container.encode(InputType.scroll, forKey: .type)
            try container.encode(direction, forKey: .direction)
        }
    }
}

public enum SecondaryInputCatalog {
    public static func buttonInputs(excluding primaryButton: MouseButton) -> [SecondaryInput] {
        MouseButton.allCases
            .filter { $0 != primaryButton }
            .map(SecondaryInput.button)
    }

    public static var scrollInputs: [SecondaryInput] {
        ScrollDirection.allCases.map(SecondaryInput.scroll)
    }

    public static func allInputs(excluding primaryButton: MouseButton) -> [SecondaryInput] {
        buttonInputs(excluding: primaryButton) + scrollInputs
    }
}
