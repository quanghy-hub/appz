import Foundation

public enum ButtonTrigger: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case singleClick
    case doubleClick
    case longHold

    public var id: String {
        rawValue
    }

    public var displayName: String {
        TapMouseStrings.ButtonTriggers.displayName(self)
    }
}

public struct ButtonActionMapping: Codable, Hashable, Identifiable, Sendable {
    public var trigger: ButtonTrigger
    public var enabled: Bool
    public var action: UserAction?
    public var shortcut: KeyboardShortcut?

    public init(
        trigger: ButtonTrigger,
        enabled: Bool = false,
        action: UserAction? = nil,
        shortcut: KeyboardShortcut? = nil
    ) {
        self.trigger = trigger
        self.enabled = enabled
        self.action = action
        self.shortcut = shortcut
    }

    public var id: String {
        trigger.id
    }

    public var effectiveAction: UserAction? {
        action ?? shortcut.map(UserAction.customShortcut)
    }

    public var isActive: Bool {
        enabled && (effectiveAction?.isExecutable == true)
    }
}

public struct ButtonActionProfile: Codable, Hashable, Identifiable, Sendable {
    public var button: MouseButton
    public var mappings: [ButtonActionMapping]

    public init(
        button: MouseButton,
        mappings: [ButtonActionMapping] = ButtonTrigger.allCases.map { ButtonActionMapping(trigger: $0) }
    ) {
        self.button = button
        self.mappings = mappings.normalizedForAllTriggers()
    }

    public var id: Int {
        button.rawValue
    }

    public var activeMappings: [ButtonActionMapping] {
        mappings.filter(\.isActive)
    }

    public func mapping(for trigger: ButtonTrigger) -> ButtonActionMapping? {
        mappings.first { $0.trigger == trigger }
    }

    private enum CodingKeys: String, CodingKey {
        case button
        case mappings
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        button = try container.decode(MouseButton.self, forKey: .button)
        mappings = (
            container.decodeLossyArray(ButtonActionMapping.self, forKey: .mappings)
                ?? ButtonTrigger.allCases.map { ButtonActionMapping(trigger: $0) }
        ).normalizedForAllTriggers()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(button, forKey: .button)
        try container.encode(mappings, forKey: .mappings)
    }
}

public struct ButtonActionSettings: Codable, Hashable, Sendable {
    public var profiles: [ButtonActionProfile]
    public var timing: ButtonActionTiming

    public init(
        profiles: [ButtonActionProfile] = ButtonActionSettings.defaultProfiles,
        timing: ButtonActionTiming = .default
    ) {
        self.profiles = profiles.normalizedForAllButtons()
        self.timing = timing
    }

    private enum CodingKeys: String, CodingKey {
        case profiles
        case timing
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        profiles = (
            container.decodeLossyArray(ButtonActionProfile.self, forKey: .profiles)
                ?? ButtonActionSettings.defaultProfiles
        ).normalizedForAllButtons()
        timing = try container.decodeIfPresent(ButtonActionTiming.self, forKey: .timing) ?? .default
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(profiles, forKey: .profiles)
        try container.encode(timing, forKey: .timing)
    }

    public static var `default`: ButtonActionSettings {
        ButtonActionSettings()
    }

    public static var defaultProfiles: [ButtonActionProfile] {
        MouseButton.allCases.map { ButtonActionProfile(button: $0) }
    }

    public func profile(for button: MouseButton) -> ButtonActionProfile? {
        profiles.first { $0.button == button }
    }

    public func mapping(button: MouseButton, trigger: ButtonTrigger) -> ButtonActionMapping? {
        profile(for: button)?.mapping(for: trigger)
    }

    public mutating func upsertMapping(
        button: MouseButton,
        trigger: ButtonTrigger,
        enabled: Bool,
        action: UserAction?
    ) {
        ensureProfile(for: button)
        guard let profileIndex = profiles.firstIndex(where: { $0.button == button }) else {
            return
        }
        if let mappingIndex = profiles[profileIndex].mappings.firstIndex(where: { $0.trigger == trigger }) {
            profiles[profileIndex].mappings[mappingIndex].enabled = enabled
            profiles[profileIndex].mappings[mappingIndex].action = action
            profiles[profileIndex].mappings[mappingIndex].shortcut = nil
        } else {
            profiles[profileIndex].mappings.append(
                ButtonActionMapping(trigger: trigger, enabled: enabled, action: action)
            )
            profiles[profileIndex].mappings = profiles[profileIndex].mappings.normalizedForAllTriggers()
        }
    }

    public mutating func upsertMapping(
        button: MouseButton,
        trigger: ButtonTrigger,
        enabled: Bool,
        shortcut: KeyboardShortcut?
    ) {
        upsertMapping(
            button: button,
            trigger: trigger,
            enabled: enabled,
            action: shortcut.map(UserAction.customShortcut)
        )
    }

    public mutating func clearShortcut(button: MouseButton, trigger: ButtonTrigger) {
        guard let profileIndex = profiles.firstIndex(where: { $0.button == button }),
              let mappingIndex = profiles[profileIndex].mappings.firstIndex(where: { $0.trigger == trigger })
        else { return }
        profiles[profileIndex].mappings[mappingIndex].enabled = false
        profiles[profileIndex].mappings[mappingIndex].action = nil
        profiles[profileIndex].mappings[mappingIndex].shortcut = nil
    }

    private mutating func ensureProfile(for button: MouseButton) {
        if profiles.contains(where: { $0.button == button }) {
            return
        }
        profiles.append(ButtonActionProfile(button: button))
        profiles = profiles.normalizedForAllButtons()
    }
}

public struct ButtonActionTiming: Codable, Hashable, Sendable {
    public private(set) var doubleClickWindowMS: Int
    public private(set) var minimumDoubleClickIntervalMS: Int
    public private(set) var longHoldDelayMS: Int

    public init(
        doubleClickWindowMS: Int = 320,
        minimumDoubleClickIntervalMS: Int = 80,
        longHoldDelayMS: Int = 500
    ) {
        self.doubleClickWindowMS = Self.clamped(doubleClickWindowMS, min: 200, max: 800)
        self.minimumDoubleClickIntervalMS = Self.clampedMinimumDoubleClickInterval(
            minimumDoubleClickIntervalMS,
            doubleClickWindowMS: self.doubleClickWindowMS
        )
        self.longHoldDelayMS = Self.clamped(longHoldDelayMS, min: 250, max: 1500)
    }

    private enum CodingKeys: String, CodingKey {
        case doubleClickWindowMS
        case minimumDoubleClickIntervalMS
        case longHoldDelayMS
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            doubleClickWindowMS: container.decodeIfPresent(Int.self, forKey: .doubleClickWindowMS) ?? 320,
            minimumDoubleClickIntervalMS: container.decodeIfPresent(Int.self, forKey: .minimumDoubleClickIntervalMS) ?? 80,
            longHoldDelayMS: container.decodeIfPresent(Int.self, forKey: .longHoldDelayMS) ?? 500
        )
    }

    public static var `default`: ButtonActionTiming {
        ButtonActionTiming()
    }

    public var doubleClickWindow: TimeInterval {
        Double(doubleClickWindowMS) / 1000.0
    }

    public var minimumDoubleClickInterval: TimeInterval {
        Double(minimumDoubleClickIntervalMS) / 1000.0
    }

    public var longHoldDelay: TimeInterval {
        Double(longHoldDelayMS) / 1000.0
    }

    public mutating func setMinimumDoubleClickIntervalMS(_ value: Int) {
        minimumDoubleClickIntervalMS = Self.clampedMinimumDoubleClickInterval(
            value,
            doubleClickWindowMS: doubleClickWindowMS
        )
    }

    public mutating func setDoubleClickWindowMS(_ value: Int) {
        doubleClickWindowMS = Self.clamped(value, min: 200, max: 800)
        minimumDoubleClickIntervalMS = Self.clampedMinimumDoubleClickInterval(
            minimumDoubleClickIntervalMS,
            doubleClickWindowMS: doubleClickWindowMS
        )
    }

    public mutating func setLongHoldDelayMS(_ value: Int) {
        longHoldDelayMS = Self.clamped(value, min: 250, max: 1500)
    }

    public static func clamped(_ value: Int, min: Int, max: Int) -> Int {
        Swift.min(Swift.max(value, min), max)
    }

    private static func clampedMinimumDoubleClickInterval(
        _ value: Int,
        doubleClickWindowMS: Int
    ) -> Int {
        clamped(value, min: 0, max: max(0, doubleClickWindowMS - 40))
    }
}

public extension [ButtonActionProfile] {
    func normalizedForAllButtons() -> [ButtonActionProfile] {
        MouseButton.allCases.map { button in
            if var profile = first(where: { $0.button == button }) {
                profile.mappings = profile.mappings.normalizedForAllTriggers()
                return profile
            }
            return ButtonActionProfile(button: button)
        }
    }
}

public extension [ButtonActionMapping] {
    func normalizedForAllTriggers() -> [ButtonActionMapping] {
        ButtonTrigger.allCases.map { trigger in
            first { $0.trigger == trigger } ?? ButtonActionMapping(trigger: trigger)
        }
    }
}
