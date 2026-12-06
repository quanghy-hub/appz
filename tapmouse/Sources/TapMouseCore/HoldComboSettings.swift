import AppzHotKey
import Foundation

public struct SecondaryMapping: Codable, Hashable, Identifiable, Sendable {
    public var secondary: SecondaryInput
    public var enabled: Bool
    public var action: UserAction?
    public var shortcut: AppzShortcut?

    public init(
        secondary: SecondaryInput,
        enabled: Bool = false,
        action: UserAction? = nil,
        shortcut: AppzShortcut? = nil
    ) {
        self.secondary = secondary
        self.enabled = enabled
        self.action = action
        self.shortcut = shortcut
    }

    public var id: String {
        secondary.id
    }

    public var effectiveAction: UserAction? {
        action ?? shortcut.map(UserAction.customShortcut)
    }

    public var isActive: Bool {
        enabled && (effectiveAction?.isExecutable == true)
    }

    private enum CodingKeys: String, CodingKey {
        case secondary
        case enabled
        case action
        case shortcut
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            secondary: container.decode(SecondaryInput.self, forKey: .secondary),
            enabled: container.decodeLossy(Bool.self, forKey: .enabled, from: decoder, fallback: false),
            action: container.decodeLossyOptional(UserAction.self, forKey: .action, from: decoder),
            shortcut: container.decodeLossyOptional(AppzShortcut.self, forKey: .shortcut, from: decoder)?.arrowNormalized
        )
    }
}

public struct HoldLayer: Codable, Hashable, Identifiable, Sendable {
    public var primaryButton: MouseButton
    public var enabled: Bool
    public var secondaryMappings: [SecondaryMapping]

    public init(
        primaryButton: MouseButton,
        enabled: Bool,
        secondaryMappings: [SecondaryMapping] = []
    ) {
        self.primaryButton = primaryButton
        self.enabled = primaryButton.canBeHoldComboPrimary && enabled
        self.secondaryMappings = secondaryMappings
    }

    public var id: Int {
        primaryButton.rawValue
    }

    public var activeMappings: [SecondaryMapping] {
        secondaryMappings.filter(\.isActive)
    }

    private enum CodingKeys: String, CodingKey {
        case primaryButton
        case enabled
        case secondaryMappings
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        primaryButton = try container.decode(MouseButton.self, forKey: .primaryButton)
        let decodedEnabled = container.decodeLossy(Bool.self, forKey: .enabled, from: decoder, fallback: false)
        enabled = primaryButton.canBeHoldComboPrimary && decodedEnabled
        secondaryMappings = container.decodeLossyArray(
            SecondaryMapping.self,
            forKey: .secondaryMappings,
            path: "holdCombo.layers[].secondaryMappings",
            decoder: decoder
        ) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(primaryButton, forKey: .primaryButton)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(secondaryMappings, forKey: .secondaryMappings)
    }
}

public struct HoldComboTiming: Codable, Hashable, Sendable {
    public var tapActionDelayMS: Int {
        didSet {
            tapActionDelayMS = Self.clamped(tapActionDelayMS, min: 200, max: 800)
        }
    }

    public var scrollStepThreshold: Int {
        didSet {
            scrollStepThreshold = Swift.max(1, scrollStepThreshold)
        }
    }

    public var scrollRepeatIntervalMS: Int {
        didSet {
            scrollRepeatIntervalMS = Self.clamped(scrollRepeatIntervalMS, min: 20, max: 1000)
        }
    }

    public init(
        tapActionDelayMS: Int = 250,
        scrollStepThreshold: Int = 1,
        scrollRepeatIntervalMS: Int = 80
    ) {
        self.tapActionDelayMS = Self.clamped(tapActionDelayMS, min: 200, max: 800)
        self.scrollStepThreshold = Swift.max(1, scrollStepThreshold)
        self.scrollRepeatIntervalMS = Self.clamped(scrollRepeatIntervalMS, min: 20, max: 1000)
    }

    private enum CodingKeys: String, CodingKey {
        case tapActionDelayMS
        case scrollStepThreshold
        case scrollRepeatIntervalMS
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawTapActionDelayMS = container.decodeLossy(Int.self, forKey: .tapActionDelayMS, from: decoder, fallback: 250)
        let rawScrollStepThreshold = container.decodeLossy(Int.self, forKey: .scrollStepThreshold, from: decoder, fallback: 1)
        let rawScrollRepeatIntervalMS = container.decodeLossy(
            Int.self,
            forKey: .scrollRepeatIntervalMS,
            from: decoder,
            fallback: 80
        )
        self.init(
            tapActionDelayMS: rawTapActionDelayMS,
            scrollStepThreshold: rawScrollStepThreshold,
            scrollRepeatIntervalMS: rawScrollRepeatIntervalMS
        )
    }

    public var tapActionDelay: TimeInterval {
        Double(tapActionDelayMS) / 1000.0
    }

    public mutating func setTapActionDelayMS(_ value: Int) {
        tapActionDelayMS = Self.clamped(value, min: 200, max: 800)
    }

    public mutating func setScrollStepThreshold(_ value: Int) {
        scrollStepThreshold = Swift.max(1, value)
    }

    public mutating func setScrollRepeatIntervalMS(_ value: Int) {
        scrollRepeatIntervalMS = Self.clamped(value, min: 20, max: 1000)
    }

    public static func clamped(_ value: Int, min: Int, max: Int) -> Int {
        Swift.min(Swift.max(value, min), max)
    }
}

public struct HoldComboSettings: Codable, Hashable, Sendable {
    public var layers: [HoldLayer]
    public var blockOriginalSecondaryInput: Bool
    public var timing: HoldComboTiming

    public init(
        layers: [HoldLayer] = HoldComboSettings.defaultLayers,
        blockOriginalSecondaryInput: Bool = true,
        timing: HoldComboTiming = HoldComboTiming()
    ) {
        self.layers = layers.normalizedForAllPrimaryButtons()
        self.blockOriginalSecondaryInput = blockOriginalSecondaryInput
        self.timing = timing
    }

    private enum CodingKeys: String, CodingKey {
        case layers
        case blockOriginalSecondaryInput
        case timing
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        layers = (
            container.decodeLossyArray(
                HoldLayer.self,
                forKey: .layers,
                path: "holdCombo.layers",
                decoder: decoder
            )
                ?? HoldComboSettings.defaultLayers
        ).normalizedForAllPrimaryButtons()
        blockOriginalSecondaryInput = container.decodeLossy(
            Bool.self,
            forKey: .blockOriginalSecondaryInput,
            from: decoder,
            fallback: true
        )
        timing = container.decodeLossy(HoldComboTiming.self, forKey: .timing, from: decoder, fallback: HoldComboTiming())
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(layers, forKey: .layers)
        try container.encode(blockOriginalSecondaryInput, forKey: .blockOriginalSecondaryInput)
        try container.encode(timing, forKey: .timing)
    }

    public static var `default`: HoldComboSettings {
        HoldComboSettings()
    }

    public static var defaultLayers: [HoldLayer] {
        MouseButton.allCases.map { button in
            HoldLayer(
                primaryButton: button,
                enabled: button.canBeHoldComboPrimary && (button == .button3 || button == .button4)
            )
        }
    }

    public func layer(for primaryButton: MouseButton) -> HoldLayer? {
        layers.first { $0.primaryButton == primaryButton }
    }

    public func mapping(primaryButton: MouseButton, secondary: SecondaryInput) -> SecondaryMapping? {
        layer(for: primaryButton)?.secondaryMappings.first { $0.secondary == secondary }
    }

    public mutating func setLayerEnabled(_ enabled: Bool, for primaryButton: MouseButton) {
        ensureLayer(for: primaryButton)
        if let index = layers.firstIndex(where: { $0.primaryButton == primaryButton }) {
            layers[index].enabled = primaryButton.canBeHoldComboPrimary && enabled
        }
    }

    public mutating func upsertMapping(
        primaryButton: MouseButton,
        secondary: SecondaryInput,
        enabled: Bool,
        action: UserAction?
    ) {
        ensureLayer(for: primaryButton)
        guard let layerIndex = layers.firstIndex(where: { $0.primaryButton == primaryButton }) else {
            return
        }

        if let mappingIndex = layers[layerIndex].secondaryMappings.firstIndex(where: { $0.secondary == secondary }) {
            layers[layerIndex].secondaryMappings[mappingIndex].enabled = enabled
            layers[layerIndex].secondaryMappings[mappingIndex].action = action
            layers[layerIndex].secondaryMappings[mappingIndex].shortcut = nil
        } else {
            layers[layerIndex].secondaryMappings.append(
                SecondaryMapping(secondary: secondary, enabled: enabled, action: action)
            )
        }
    }

    public mutating func upsertMapping(
        primaryButton: MouseButton,
        secondary: SecondaryInput,
        enabled: Bool,
        shortcut: AppzShortcut?
    ) {
        upsertMapping(
            primaryButton: primaryButton,
            secondary: secondary,
            enabled: enabled,
            action: shortcut.map(UserAction.customShortcut)
        )
    }

    public mutating func clearShortcut(primaryButton: MouseButton, secondary: SecondaryInput) {
        upsertMapping(primaryButton: primaryButton, secondary: secondary, enabled: false, action: nil)
    }

    private mutating func ensureLayer(for primaryButton: MouseButton) {
        if layers.contains(where: { $0.primaryButton == primaryButton }) {
            return
        }
        layers.append(
            HoldLayer(
                primaryButton: primaryButton,
                enabled: primaryButton.canBeHoldComboPrimary && (primaryButton == .button3 || primaryButton == .button4)
            )
        )
        layers = layers.normalizedForAllPrimaryButtons()
    }
}

public extension [HoldLayer] {
    func normalizedForAllPrimaryButtons() -> [HoldLayer] {
        MouseButton.allCases.map { button in
            first { $0.primaryButton == button }
                ?? HoldLayer(
                    primaryButton: button,
                    enabled: button.canBeHoldComboPrimary && (button == .button3 || button == .button4)
                )
        }
    }
}
