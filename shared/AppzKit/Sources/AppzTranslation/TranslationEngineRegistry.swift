import Foundation

/// Ordered registry of translation providers.
///
/// Engines are registered by display name (settings are name based) and also expose a
/// stable `TranslationEngineIdentifier` so routing decisions don't depend on localised names.
@MainActor
public final class TranslationEngineRegistry {
    /// Order in which fallback engines are tried after the active engine fails.
    static let fallbackOrder: [TranslationEngineIdentifier] = [.google, .myMemory, .youdao, .offline]

    private var engines: [String: TranslationEngine]

    public init(engines: [TranslationEngine]) {
        self.engines = Dictionary(uniqueKeysWithValues: engines.map { ($0.name, $0) })
    }

    public init(youdaoAppId: String = "", youdaoAppKey: String = "") {
        let offline = OfflineTranslator()
        engines = [
            "Google Translate": GoogleTranslator(),
            "MyMemory Translate": MyMemoryTranslator(),
            "Youdao Translate": YoudaoTranslator(appId: youdaoAppId, appKey: youdaoAppKey),
            "Offline (en→vi)": offline
        ]
    }

    public var availableEngineNames: [String] {
        engines.keys.sorted { lhs, rhs in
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

    func register(engine: TranslationEngine) {
        engines[engine.name] = engine
    }

    public func contains(_ engineName: String) -> Bool {
        if engines[engineName] != nil {
            return true
        }
        if engineName == "Offline phrasebook" {
            return engines["Offline (en→vi)"] != nil
        }
        if engineName == "Offline (en→vi)" {
            return engines["Offline phrasebook"] != nil
        }
        return false
    }

    public func engine(named engineName: String) -> TranslationEngine? {
        if let engine = engines[engineName] {
            return engine
        }
        if engineName == "Offline phrasebook" {
            return engines["Offline (en→vi)"]
        }
        if engineName == "Offline (en→vi)" {
            return engines["Offline phrasebook"]
        }
        return nil
    }

    /// The phrasebook engine, under whichever display name it was registered with.
    public var offlineEngine: TranslationEngine? {
        engine(named: "Offline (en→vi)") ?? engine(named: "Offline phrasebook")
    }

    var youdaoEngine: YoudaoTranslator? {
        engine(named: "Youdao Translate") as? YoudaoTranslator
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
            guard let engine = engines.values.first(where: { $0.identifier == identifier }), engine.name != primaryName,
                  engine.identifier != primaryIdentifier else { return nil }
            return engine
        }
        let orderedNames = Set(ordered.map(\.name))
        let rest = availableEngineNames
            .compactMap { engines[$0] }
            .filter { $0.name != primaryName && !orderedNames.contains($0.name) }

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
