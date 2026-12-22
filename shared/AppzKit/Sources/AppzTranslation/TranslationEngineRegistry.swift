import Foundation

/// Ordered registry of translation providers.
///
/// Engines are keyed internally by stable `TranslationEngineIdentifier` (custom engines,
/// which share `.custom`, are keyed by display name). Display names remain the UI-facing
/// surface (`availableEngineNames`, `engine(named:)`), but routing/fallback decisions use
/// identifiers so they never depend on localised name strings. Duplicate registrations
/// are deduped defensively (first registration wins) instead of trapping.
@MainActor
public final class TranslationEngineRegistry {
    /// Order in which fallback engines are tried after the active engine fails.
    static let fallbackOrder: [TranslationEngineIdentifier] = [.google, .myMemory, .youdao, .offline]

    private var enginesByIdentifier: [TranslationEngineIdentifier: TranslationEngine] = [:]
    /// Custom engines (identifier `.custom`) keyed by display name.
    private var customEnginesByName: [String: TranslationEngine] = [:]
    /// Display name shown in `availableEngineNames` per identifier (the default registry
    /// historically lists the offline engine as "Offline (en→vi)").
    private var displayNames: [TranslationEngineIdentifier: String] = [:]

    public init(engines: [TranslationEngine]) {
        for engine in engines {
            register(engine: engine)
        }
    }

    public init(youdaoAppId: String = "", youdaoAppKey: String = "") {
        register(engine: GoogleTranslator())
        register(engine: MyMemoryTranslator())
        register(engine: YoudaoTranslator(appId: youdaoAppId, appKey: youdaoAppKey))
        register(engine: OfflineTranslator(), displayName: "Offline (en→vi)")
    }

    /// All registered engines, without duplicates.
    private var allEngines: [TranslationEngine] {
        enginesByIdentifier.values.map(\.self) + customEnginesByName.values.map(\.self)
    }

    public var availableEngineNames: [String] {
        allEngines
            .map { displayName(for: $0) }
            .sorted { lhs, rhs in
                let lhsPriority = Self.priority(for: lhs)
                let rhsPriority = Self.priority(for: rhs)
                switch (lhsPriority, rhsPriority) {
                case let (l?, r?):
                    return l == r ? lhs.localizedStandardCompare(rhs) == .orderedAscending : l < r
                case (.some, .none):
                    return true
                case (.none, .some):
                    return false
                case (.none, .none):
                    return lhs.localizedStandardCompare(rhs) == .orderedAscending
                }
            }
    }

    private static func priority(for name: String) -> Int? {
        if name == "Google Translate" || name == "Google" {
            return 0
        }
        if name == "MyMemory Translate" || name == "MyMemory" {
            return 1
        }
        if name == "Youdao Translate" || name == "Youdao" {
            return 2
        }
        return nil
    }

    /// Display name for an engine instance as shown in `availableEngineNames`.
    func displayName(for engine: TranslationEngine) -> String {
        displayNames[engine.identifier] ?? engine.name
    }

    /// Display name registered for an identifier, if any.
    public func displayName(for identifier: TranslationEngineIdentifier) -> String? {
        guard let engine = enginesByIdentifier[identifier] else { return nil }
        return displayNames[identifier] ?? engine.name
    }

    func register(engine: TranslationEngine) {
        register(engine: engine, displayName: engine.name)
    }

    private func register(engine: TranslationEngine, displayName: String) {
        if engine.identifier == .custom {
            if customEnginesByName[engine.name] == nil {
                customEnginesByName[engine.name] = engine
            }
            return
        }
        guard enginesByIdentifier[engine.identifier] == nil else { return }
        enginesByIdentifier[engine.identifier] = engine
        displayNames[engine.identifier] = displayName
    }

    /// Canonical display names of the offline phrasebook engine; both spellings resolve to whichever
    /// name it was registered under (registry key vs `OfflineTranslator.name`).
    static let offlineCanonicalNames = ["Offline (en→vi)", "Offline phrasebook"]

    /// Engine for a stable identifier (`.custom` engines are not keyed by identifier; use names).
    public func engine(identifier: TranslationEngineIdentifier) -> TranslationEngine? {
        enginesByIdentifier[identifier]
    }

    /// Stable identifier for a display name (including legacy aliases), if registered/mappable.
    public func identifier(forEngineNamed engineName: String) -> TranslationEngineIdentifier? {
        if let engine = engine(named: engineName) {
            return engine.identifier
        }
        return TranslationEngineIdentifier(legacyDisplayName: engineName)
    }

    public func engine(named engineName: String) -> TranslationEngine? {
        if let engine = customEnginesByName[engineName] {
            return engine
        }
        if let identifier = TranslationEngineIdentifier(legacyDisplayName: engineName),
           let engine = enginesByIdentifier[identifier]
        {
            return engine
        }
        // Exact display-name match (e.g. a custom-named standard engine), then name match.
        return allEngines.first { displayName(for: $0) == engineName || $0.name == engineName }
    }

    /// The phrasebook engine, under whichever display name it was registered with.
    public var offlineEngine: TranslationEngine? {
        enginesByIdentifier[.offline]
    }

    var youdaoEngine: YoudaoTranslator? {
        enginesByIdentifier[.youdao] as? YoudaoTranslator
    }

    /// Engines to try after `primaryName` failed, in explicit `fallbackOrder`.
    ///
    /// - Parameters:
    ///   - primaryName: Display name of the engine that already failed.
    ///   - from/to: Language pair; the offline phrasebook is only offered for pairs it ships.
    ///   - includeOffline: `false` when offline translation is disabled in settings.
    public func fallbackCandidates(
        excluding primaryName: String,
        from: Language,
        to: Language,
        includeOffline: Bool
    ) -> [TranslationEngine] {
        let primaryIdentifier = engine(named: primaryName)?.identifier
        let ordered = Self.fallbackOrder.compactMap { identifier -> TranslationEngine? in
            guard let engine = enginesByIdentifier[identifier],
                  engine.identifier != primaryIdentifier,
                  displayName(for: engine) != primaryName,
                  engine.name != primaryName
            else { return nil }
            return engine
        }
        let orderedIDs = Set(ordered.map(\.identifier))
        let orderedNames = Set(ordered.map(\.name))
        // Custom engines follow, in available-name order, excluding the primary.
        let rest = availableEngineNames
            .compactMap { name -> TranslationEngine? in
                // Resolve back through names without re-matching standard engines.
                customEnginesByName[name] ?? allEngines.first { displayName(for: $0) == name && $0.identifier == .custom }
            }
            .filter { $0.name != primaryName && !orderedNames.contains($0.name) && !orderedIDs.contains($0.identifier) }

        return (ordered + rest).filter { engine in
            if engine.isOffline {
                guard includeOffline else { return false }
                return engine.supports(from: from, to: to)
            }
            return engine.supports(from: from, to: to)
        }
    }

    public func updateYoudaoCredentials(appId: String, appKey: String) {
        youdaoEngine?.updateCredentials(appId: appId, appKey: appKey)
    }
}
