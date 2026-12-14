import AppzHotKey
import Foundation

public struct TrackpadGestureMapping: Codable, Hashable, Identifiable, Sendable {
    public var gesture: TrackpadGestureID
    public var enabled: Bool
    public var action: UserAction?
    public var shortcut: AppzShortcut?
    public var advanced: TrackpadGestureAdvancedSettings

    public init(
        gesture: TrackpadGestureID,
        enabled: Bool = false,
        action: UserAction? = nil,
        shortcut: AppzShortcut? = nil,
        advanced: TrackpadGestureAdvancedSettings = TrackpadGestureAdvancedSettings()
    ) {
        self.gesture = gesture
        self.enabled = enabled
        self.action = action
        self.shortcut = shortcut
        self.advanced = advanced
    }

    private enum CodingKeys: String, CodingKey {
        case gesture
        case enabled
        case action
        case shortcut
        case advanced
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // `gesture` là khoá bắt buộc: mapping có gesture lạ bị bỏ bởi `decodeLossyArray`
        // (chỉ mất đúng mapping đó, phần còn lại của config vẫn sống).
        try self.init(
            gesture: container.decode(TrackpadGestureID.self, forKey: .gesture),
            enabled: container.decodeLossy(Bool.self, forKey: .enabled, from: decoder, fallback: false),
            action: container.decodeLossyOptional(UserAction.self, forKey: .action, from: decoder),
            shortcut: container.decodeLossyOptional(AppzShortcut.self, forKey: .shortcut, from: decoder)?.arrowNormalized,
            advanced: container.decodeLossy(
                TrackpadGestureAdvancedSettings.self,
                forKey: .advanced,
                from: decoder,
                fallback: TrackpadGestureAdvancedSettings()
            )
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(gesture, forKey: .gesture)
        try container.encode(enabled, forKey: .enabled)
        try container.encodeIfPresent(action, forKey: .action)
        try container.encodeIfPresent(shortcut, forKey: .shortcut)
        try container.encode(advanced, forKey: .advanced)
    }

    public var id: String {
        gesture.id
    }

    public var effectiveAction: UserAction? {
        action ?? shortcut.map(UserAction.customShortcut)
    }

    public var isActive: Bool {
        enabled && (effectiveAction?.isExecutable == true)
    }

    public var usesSystemDefault: Bool {
        gesture.nativeDefault != nil && !isActive
    }

    public var suppressesNativeDefault: Bool {
        gesture.nativeDefault != nil && isActive
    }
}

/// - Deprecated: dead settings key (#45). Kept only so old configs decode; runtime never reads it
///   (except round-tripping the stored value). Do not add new UI/logic.
@available(*, deprecated, message: "Dead key kept for config decoding compatibility (#45); runtime ignores it.")
public enum TrackpadConflictRule: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case allowBoth
    case preferCustom
    case requireModifier
    case disabled

    public var id: String {
        rawValue
    }

    public var displayName: String {
        TapMouseStrings.TrackpadConflictRules.displayName(self)
    }
}

/// - Deprecated: dead settings key (#45). Kept only so old configs decode; runtime ignores it.
@available(*, deprecated, message: "Dead key kept for config decoding compatibility (#45); runtime ignores it.")
public enum TrackpadSensitivity: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case low
    case medium
    case high

    public var id: String {
        rawValue
    }
}

/// Cài đặt nâng cao theo từng gesture. **Chỉ `cooldownMS` được runtime đọc** (TrackpadGestureController).
/// Các trường còn lại (sensitivity, minimumDistance, maximumDurationMS, holdDurationMS, conflictRule,
/// requiredModifiers) được giữ để đọc/ghi config cũ, không ảnh hưởng nhận dạng: ngưỡng thật nằm ở
/// `TrackpadTuningSettings`. Đừng thêm UI/logic dựa vào chúng mà chưa nối vào recognizer.
public struct TrackpadGestureAdvancedSettings: Codable, Hashable, Sendable {
    /// - Deprecated: dead key (#45), decoded for compat only.
    public var sensitivity: TrackpadSensitivity
    public var minimumDistance: Double
    public var maximumDurationMS: Int
    public var holdDurationMS: Int
    public var cooldownMS: Int
    public var conflictRule: TrackpadConflictRule
    public var requiredModifiers: [AppzKeyModifier]

    public init(
        sensitivity: TrackpadSensitivity = .medium,
        minimumDistance: Double = 30,
        maximumDurationMS: Int = 500,
        holdDurationMS: Int = 450,
        cooldownMS: Int = 300,
        conflictRule: TrackpadConflictRule = .allowBoth,
        requiredModifiers: [AppzKeyModifier] = []
    ) {
        self.sensitivity = sensitivity
        self.minimumDistance = minimumDistance
        self.maximumDurationMS = maximumDurationMS
        self.holdDurationMS = holdDurationMS
        self.cooldownMS = cooldownMS
        self.conflictRule = conflictRule
        self.requiredModifiers = requiredModifiers
    }

    private enum CodingKeys: String, CodingKey {
        case sensitivity
        case minimumDistance
        case maximumDurationMS
        case holdDurationMS
        case cooldownMS
        case conflictRule
        case requiredModifiers
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            sensitivity: container.decodeLossy(
                TrackpadSensitivity.self,
                forKey: .sensitivity,
                from: decoder,
                fallback: .medium
            ),
            minimumDistance: container.decodeLossy(Double.self, forKey: .minimumDistance, from: decoder, fallback: 30),
            maximumDurationMS: container.decodeLossy(Int.self, forKey: .maximumDurationMS, from: decoder, fallback: 500),
            holdDurationMS: container.decodeLossy(Int.self, forKey: .holdDurationMS, from: decoder, fallback: 450),
            cooldownMS: container.decodeLossy(Int.self, forKey: .cooldownMS, from: decoder, fallback: 300),
            conflictRule: container.decodeLossy(
                TrackpadConflictRule.self,
                forKey: .conflictRule,
                from: decoder,
                fallback: .allowBoth
            ),
            requiredModifiers: container.decodeLossyArray(
                AppzKeyModifier.self,
                forKey: .requiredModifiers,
                decoder: decoder
            ) ?? []
        )
    }
}

public struct TrackpadSettings: Codable, Hashable, Sendable {
    public var profileName: String
    public var mappings: [TrackpadGestureMapping]
    /// Legacy: được lưu/đọc để tương thích config cũ nhưng recognizer KHÔNG dùng. Độ rộng vùng cạnh thật là
    /// `TrackpadTuningSettings.leftForceEdgeWidthPercent`/`rightEdgeWidthPercent`.
    public var edgeWidthPercent: Double
    public var runtimeEnabled: Bool
    public var captureMode: TrackpadCaptureMode
    public var tuning: TrackpadTuningSettings

    public init(
        profileName: String = "Global",
        mappings: [TrackpadGestureMapping] = TrackpadSettings.defaultMappings,
        edgeWidthPercent: Double = 25,
        runtimeEnabled: Bool = true,
        captureMode: TrackpadCaptureMode = .privateRawTouch,
        tuning: TrackpadTuningSettings = .default
    ) {
        self.profileName = profileName
        self.mappings = mappings.normalizedForAllTrackpadGestures()
        self.edgeWidthPercent = max(edgeWidthPercent, 25)
        self.runtimeEnabled = runtimeEnabled
        self.captureMode = captureMode
        self.tuning = tuning
    }

    private enum CodingKeys: String, CodingKey {
        case profileName
        case mappings
        case edgeWidthPercent
        case runtimeEnabled
        case captureMode
        case tuning
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        profileName = container.decodeLossy(String.self, forKey: .profileName, from: decoder, fallback: "Global")
        let decodedMappings = container.decodeLossyArray(
            TrackpadGestureMapping.self,
            forKey: .mappings,
            path: "trackpad.mappings",
            decoder: decoder
        ) ?? TrackpadSettings.defaultMappings
        mappings = decodedMappings.normalizedForAllTrackpadGestures()
        let decodedEdgeWidthPercent = container.decodeLossy(Double.self, forKey: .edgeWidthPercent, from: decoder, fallback: 25)
        edgeWidthPercent = max(decodedEdgeWidthPercent, 25)
        runtimeEnabled = container.decodeLossy(Bool.self, forKey: .runtimeEnabled, from: decoder, fallback: true)
        let decodedCaptureMode = container.decodeLossy(
            TrackpadCaptureMode.self,
            forKey: .captureMode,
            from: decoder,
            fallback: .privateRawTouch
        )
        captureMode = decodedCaptureMode
        tuning = container.decodeLossy(TrackpadTuningSettings.self, forKey: .tuning, from: decoder, fallback: .default)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(profileName, forKey: .profileName)
        try container.encode(mappings, forKey: .mappings)
        try container.encode(edgeWidthPercent, forKey: .edgeWidthPercent)
        try container.encode(runtimeEnabled, forKey: .runtimeEnabled)
        try container.encode(captureMode, forKey: .captureMode)
        try container.encode(tuning, forKey: .tuning)
    }

    public static var `default`: TrackpadSettings {
        TrackpadSettings()
    }

    public static var defaultMappings: [TrackpadGestureMapping] {
        TrackpadGestureCatalog.allDefinitions.map {
            let action = TrackpadGestureCatalog.defaultAction(for: $0.gesture)
            return TrackpadGestureMapping(
                gesture: $0.gesture,
                enabled: false,
                action: action
            )
        }
    }

    public func mapping(for gesture: TrackpadGestureID) -> TrackpadGestureMapping? {
        if let exact = mappings.first(where: { $0.gesture == gesture }) {
            return exact
        }
        if gesture.fingerCount == .one, gesture.kind.isOneFingerSpecialPositionKind {
            if gesture.edgeScope == nil {
                // Chỉ fallback sang mapping unscoped (edgeScope == nil);
                // không trả mapping scoped cho query unscoped (G3).
                return mappings.first {
                    $0.gesture.fingerCount == .one
                        && $0.gesture.kind == gesture.kind
                        && $0.gesture.edgeScope == nil
                }
            } else if gesture.edgeScope?.isEdgeSwipeKind == true {
                return mappings.first {
                    $0.gesture.fingerCount == .one && $0.gesture.kind == gesture.kind && $0.gesture.edgeScope == nil
                }
            }
        }
        return nil
    }

    public func activeCount(for fingerCount: TrackpadFingerCount) -> Int {
        mappings.filter { $0.gesture.fingerCount == fingerCount && $0.isActive }.count
    }

    public func activeCount(for fingerCount: TrackpadFingerCount, captureMode: TrackpadCaptureMode) -> Int {
        mappings.filter {
            $0.gesture.fingerCount == fingerCount
                && $0.isActive
                && $0.gesture.canRun(captureMode: captureMode)
        }.count
    }

    @discardableResult
    public mutating func upsertMapping(gesture: TrackpadGestureID, enabled: Bool, action: UserAction?) -> Bool {
        ensureMapping(for: gesture)
        guard let index = mappings.firstIndex(where: { $0.gesture == gesture }) else {
            return false
        }
        mappings[index].enabled = enabled
        mappings[index].action = action
        mappings[index].shortcut = nil
        return true
    }

    public mutating func clearAction(for gesture: TrackpadGestureID) {
        upsertMapping(gesture: gesture, enabled: false, action: .noAction)
    }

    public mutating func resetToSystemDefault(for gesture: TrackpadGestureID) {
        ensureMapping(for: gesture)
        guard let index = mappings.firstIndex(where: { $0.gesture == gesture }) else {
            return
        }
        mappings[index].enabled = false
        mappings[index].action = .noAction
        mappings[index].shortcut = nil
    }

    public mutating func setRuntimeEnabled(_ enabled: Bool) {
        runtimeEnabled = enabled
    }

    public mutating func setCaptureMode(_ mode: TrackpadCaptureMode) {
        captureMode = mode
    }

    private mutating func ensureMapping(for gesture: TrackpadGestureID) {
        if mappings.contains(where: { $0.gesture == gesture }) {
            return
        }
        mappings.append(TrackpadGestureMapping(gesture: gesture))
        mappings = mappings.normalizedForAllTrackpadGestures()
    }
}

public extension [TrackpadGestureMapping] {
    func normalizedForAllTrackpadGestures() -> [TrackpadGestureMapping] {
        var consumed = Set<TrackpadGestureID>()
        var normalized = TrackpadGestureCatalog.allDefinitions.map { definition in
            if var mapping = firstMapping(for: definition.gesture, consumed: &consumed) {
                mapping.gesture = definition.gesture
                if mapping.action == nil, mapping.shortcut == nil {
                    mapping.action = TrackpadGestureCatalog.defaultAction(for: definition.gesture)
                }
                return mapping
            }
            return TrackpadGestureMapping(
                gesture: definition.gesture,
                action: TrackpadGestureCatalog.defaultAction(for: definition.gesture)
            )
        }
        var seen = Set(normalized.map(\.gesture)).union(consumed)
        for mapping in self where !seen.contains(mapping.gesture) {
            seen.insert(mapping.gesture)
            normalized.append(mapping)
        }
        return normalized
    }

    private func firstMapping(
        for gesture: TrackpadGestureID,
        consumed: inout Set<TrackpadGestureID>
    ) -> TrackpadGestureMapping? {
        if let mapping = first(where: { $0.gesture == gesture }) {
            consumed.insert(mapping.gesture)
            return mapping
        }
        for alias in legacyAliases(for: gesture) {
            if let mapping = first(where: { $0.gesture == alias }) {
                consumed.insert(alias)
                return mapping
            }
        }
        return nil
    }

    private func legacyAliases(for gesture: TrackpadGestureID) -> [TrackpadGestureID] {
        switch (gesture.fingerCount, gesture.kind) {
        case (.one, .topEdgeForceRight):
            [TrackpadGestureID(fingerCount: .one, kind: .topEdgeForceCenterRight)]
        case (.one, .bottomEdgeForceRight):
            [TrackpadGestureID(fingerCount: .one, kind: .bottomEdgeForceCenterRight)]
        default:
            []
        }
    }
}
