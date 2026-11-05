import Foundation

@MainActor
final class TranslationEngineRegistry {
    private var engines: [String: TranslationEngine]

    init(engines: [TranslationEngine]) {
        self.engines = Dictionary(uniqueKeysWithValues: engines.map { ($0.name, $0) })
    }

    init(youdaoAppId: String = "", youdaoAppKey: String = "") {
        let offline = OfflineTranslator()
        engines = [
            "Google Translate": GoogleTranslator(),
            "MyMemory Translate": MyMemoryTranslator(),
            "Youdao Translate": YoudaoTranslator(appId: youdaoAppId, appKey: youdaoAppKey),
            "Offline (en→vi)": offline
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

    func engine(named engineName: String) -> TranslationEngine? {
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

    func updateYoudaoCredentials(appId: String, appKey: String) {
        (engines["Youdao Translate"] as? YoudaoTranslator)?.updateCredentials(appId: appId, appKey: appKey)
    }
}
