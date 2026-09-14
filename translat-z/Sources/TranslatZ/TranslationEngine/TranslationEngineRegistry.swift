import Foundation

@MainActor
final class TranslationEngineRegistry {
    private var engines: [String: TranslationEngine]

    init(youdaoAppId: String, youdaoAppKey: String, offlineStore: OfflineTranslationStore = .shared) {
        engines = [
            "Google Translate": GoogleTranslator(),
            "MyMemory Translate": MyMemoryTranslator(),
            "Youdao Translate": YoudaoTranslator(appId: youdaoAppId, appKey: youdaoAppKey),
            "Offline (en→vi)": OfflineTranslator(store: offlineStore),
        ]
    }

    var availableEngineNames: [String] {
        Array(engines.keys).sorted()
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
