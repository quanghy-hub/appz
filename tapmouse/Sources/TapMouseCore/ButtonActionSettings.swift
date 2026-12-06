import AppzHotKey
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
    public var shortcut: AppzShortcut?

    public init(
        trigger: ButtonTrigger,
        enabled: Bool = false,
        action: UserAction? = nil,
        shortcut: AppzShortcut? = nil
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

    private enum CodingKeys: String, CodingKey {
        case trigger
        case enabled
        case action
        case shortcut
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            trigger: container.decode(ButtonTrigger.self, forKey: .trigger),
            enabled: container.decodeLossy(Bool.self, forKey: .enabled, from: decoder, fallback: false),
            action: container.decodeLossyOptional(UserAction.self, forKey: .action, from: decoder),
            // `arrowNormalized`: config cũ không lưu `.function` cho phím mũi tên, decode xong phải thêm lại.
            shortcut: container.decodeLossyOptional(AppzShortcut.self, forKey: .shortcut, from: decoder)?.arrowNormalized
        )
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
            container.decodeLossyArray(
                ButtonActionMapping.self,
                forKey: .mappings,
                path: "buttonActions.profiles[].mappings",
                decoder: decoder
            )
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
            container.decodeLossyArray(
                ButtonActionProfile.self,
                forKey: .profiles,
                path: "buttonActions.profiles",
                decoder: decoder
            )
                ?? ButtonActionSettings.defaultProfiles
        ).normalizedForAllButtons()
        timing = container.decodeLossy(ButtonActionTiming.self, forKey: .timing, from: decoder, fallback: .default)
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
        shortcut: AppzShortcut?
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
    /// Thời gian giữ tối đa của một cú bấm còn được coi là "nhiễu contact" (bounce). 0 = tắt filter.
    /// Trước đây hằng 60ms nằm cứng trong `MouseInputNormalizer`.
    public private(set) var maximumBouncePressDurationMS: Int
    /// Bán kính (pt) quanh điểm UP mà DOWN kế tiếp vẫn bị coi là nhiễu. 0 = tắt filter vị trí.
    /// Trước đây lấy trực tiếp từ `TapMouseConstants.maximumBounceDistance`.
    public private(set) var maximumBounceDistance: Double

    public init(
        doubleClickWindowMS: Int = 320,
        minimumDoubleClickIntervalMS: Int = 80,
        longHoldDelayMS: Int = 500,
        maximumBouncePressDurationMS: Int = 60,
        maximumBounceDistance: Double = TapMouseConstants.maximumBounceDistance
    ) {
        self.doubleClickWindowMS = Self.clamped(doubleClickWindowMS, min: 200, max: 800)
        self.minimumDoubleClickIntervalMS = Self.clampedMinimumDoubleClickInterval(
            minimumDoubleClickIntervalMS,
            doubleClickWindowMS: self.doubleClickWindowMS
        )
        self.longHoldDelayMS = Self.clamped(longHoldDelayMS, min: 250, max: 1500)
        self.maximumBouncePressDurationMS = Self.clamped(maximumBouncePressDurationMS, min: 0, max: 200)
        self.maximumBounceDistance = Self.clamped(maximumBounceDistance, min: 0, max: 40)
    }

    private enum CodingKeys: String, CodingKey {
        case doubleClickWindowMS
        case minimumDoubleClickIntervalMS
        case longHoldDelayMS
        case maximumBouncePressDurationMS
        case maximumBounceDistance
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            doubleClickWindowMS: container.decodeLossy(Int.self, forKey: .doubleClickWindowMS, from: decoder, fallback: 320),
            minimumDoubleClickIntervalMS: container.decodeLossy(
                Int.self,
                forKey: .minimumDoubleClickIntervalMS,
                from: decoder,
                fallback: 80
            ),
            longHoldDelayMS: container.decodeLossy(Int.self, forKey: .longHoldDelayMS, from: decoder, fallback: 500),
            maximumBouncePressDurationMS: container.decodeLossy(
                Int.self,
                forKey: .maximumBouncePressDurationMS,
                from: decoder,
                fallback: 60
            ),
            maximumBounceDistance: container.decodeLossy(
                Double.self,
                forKey: .maximumBounceDistance,
                from: decoder,
                fallback: TapMouseConstants.maximumBounceDistance
            )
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

    /// Thời gian giữ tối đa của cú bấm được coi là nhiễu (0 = tắt filter).
    public var maximumBouncePressDuration: TimeInterval {
        Double(maximumBouncePressDurationMS) / 1000.0
    }

    public mutating func setMaximumBouncePressDurationMS(_ value: Int) {
        maximumBouncePressDurationMS = Self.clamped(value, min: 0, max: 200)
    }

    public mutating func setMaximumBounceDistance(_ value: Double) {
        maximumBounceDistance = Self.clamped(value, min: 0, max: 40)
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

    public static func clamped(_ value: Double, min: Int, max: Int) -> Double {
        Swift.min(Swift.max(value, Double(min)), Double(max))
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
