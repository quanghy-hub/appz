import Foundation

@MainActor
final class TranslationEngineRegistry {
    private var engines: [String: TranslationEngine]

    init(youdaoAppId: String, youdaoAppKey: String, offlineStore: OfflineTranslationStore = .shared) {
        engines = [
            "Google Translate": GoogleTranslator(),
            "MyMemory Translate": MyMemoryTranslator(),
            "Youdao Translate": YoudaoTranslator(appId: youdaoAppId, appKey: youdaoAppKey),
            "Offline (en→vi)": OfflineTranslator(store: offlineStore)
        ]
    }

    var availableEngineNames: [String] {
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

    func contains(_ engineName: String) -> Bool {
        engines[engineName] != nil
    }

    func engine(named engineName: String) -> TranslationEngine? {
        engines[engineName]
    }

    func updateYoudaoCredentials(appId: String, appKey: String) {
        (engines["Youdao Translate"] as? YoudaoTranslator)?.updateCredentials(appId: appId, appKey: appKey)
    }
}
