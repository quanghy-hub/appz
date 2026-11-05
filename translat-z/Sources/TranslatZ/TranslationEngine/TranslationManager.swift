import ApplicationServices
import AppzPermissions
import Combine
import Foundation

@MainActor
public class TranslationManager: ObservableObject {
    private let settingsStore: TranslationSettingsStore
    private let engineRegistry: TranslationEngineRegistry?
    private let customEngines: [String: TranslationEngine]?
    private let offlineStore: OfflineTranslationStore
    private let languageDetector: LanguageDetector

    @Published var activeEngineName: String {
        didSet {
            settingsStore.save(activeEngineName, for: TranslationSettingsStore.Key.activeEngineName)
        }
    }

    @Published var sourceLanguage: Language {
        didSet {
            settingsStore.save(sourceLanguage.rawValue, for: TranslationSettingsStore.Key.sourceLanguage)
        }
    }

    @Published var targetLanguage: Language {
        didSet {
            settingsStore.save(targetLanguage.rawValue, for: TranslationSettingsStore.Key.targetLanguage)
        }
    }

    @Published var youdaoAppId: String {
        didSet {
            settingsStore.saveYoudaoAppId(youdaoAppId)
            engineRegistry?.updateYoudaoCredentials(appId: youdaoAppId, appKey: youdaoAppKey)
            (customEngines?["Youdao Translate"] as? YoudaoTranslator)?.updateCredentials(appId: youdaoAppId, appKey: youdaoAppKey)
        }
    }

    @Published var youdaoAppKey: String {
        didSet {
            settingsStore.saveYoudaoAppKey(youdaoAppKey)
            engineRegistry?.updateYoudaoCredentials(appId: youdaoAppId, appKey: youdaoAppKey)
            (customEngines?["Youdao Translate"] as? YoudaoTranslator)?.updateCredentials(appId: youdaoAppId, appKey: youdaoAppKey)
        }
    }

    @Published var autoDetectLanguage: Bool {
        didSet {
            settingsStore.save(autoDetectLanguage, for: TranslationSettingsStore.Key.autoDetectLanguage)
        }
    }

    @Published var offlineTranslationEnabled: Bool {
        didSet {
            settingsStore.save(offlineTranslationEnabled, for: TranslationSettingsStore.Key.offlineTranslationEnabled)
            offlineStore.isEnabled = offlineTranslationEnabled
        }
    }

    @Published var hasAccessibilityAccess: Bool = false

    public func checkAccessibilityAccess() {
        hasAccessibilityAccess = MacPermissionType.accessibility.isGranted
    }

    public convenience init(offlineStore: OfflineTranslationStore = .shared) {
        self.init(
            defaults: .standard,
            credentialStore: .shared,
            offlineStore: offlineStore,
            engineRegistry: nil,
            engines: nil,
            languageDetector: LanguageDetector()
        )
    }

    init(
        defaults: UserDefaults = .standard,
        credentialStore: TranslationCredentialStore = .shared,
        offlineStore: OfflineTranslationStore = .shared,
        engineRegistry: TranslationEngineRegistry? = nil,
        engines: [TranslationEngine]? = nil,
        languageDetector: LanguageDetector = LanguageDetector()
    ) {
        let store = TranslationSettingsStore(defaults: defaults, credentialStore: credentialStore)
        settingsStore = store
        self.offlineStore = offlineStore
        self.languageDetector = languageDetector

        let settings = store.load()

        if let engines {
            customEngines = Dictionary(uniqueKeysWithValues: engines.map { ($0.name, $0) })
            self.engineRegistry = engineRegistry
        } else if let engineRegistry {
            customEngines = nil
            self.engineRegistry = engineRegistry
        } else {
            customEngines = nil
            self.engineRegistry = TranslationEngineRegistry(
                youdaoAppId: settings.youdaoAppId,
                youdaoAppKey: settings.youdaoAppKey,
                offlineStore: offlineStore
            )
        }

        activeEngineName = settings.activeEngineName
        sourceLanguage = settings.sourceLanguage
        targetLanguage = settings.targetLanguage
        youdaoAppId = settings.youdaoAppId
        youdaoAppKey = settings.youdaoAppKey
        autoDetectLanguage = settings.autoDetectLanguage
        offlineTranslationEnabled = settings.offlineTranslationEnabled
        offlineStore.isEnabled = offlineTranslationEnabled
        store.migrateLegacyYoudaoCredentials(
            appId: settings.youdaoAppId,
            appKey: settings.youdaoAppKey
        )

        if let customEngines {
            if !customEngines.keys.contains(activeEngineName) {
                activeEngineName = customEngines.keys.sorted().first ?? "Google Translate"
            }
        } else if let engineRegistry, !engineRegistry.contains(activeEngineName) {
            activeEngineName = "Google Translate"
        }

        checkAccessibilityAccess()
    }

    public var availableEngines: [String] {
        if let customEngines {
            return customEngines.keys.sorted()
        }
        return engineRegistry?.availableEngineNames ?? []
    }

    public func translate(text: String) async throws -> TranslationResult {
        let from: Language
        let to: Language

        if autoDetectLanguage {
            let langs = detectLanguage(of: text)
            from = langs.from
            to = langs.to
        } else {
            from = sourceLanguage
            to = targetLanguage
        }

        // Offline-first: phrasebook works without download, Bergamot needs isReady — handled inside tryTranslateResult
        if offlineTranslationEnabled,
           offlineStore.isPairSupported(source: from, target: to),
           let offlineEngine = (customEngines?["Offline (en→vi)"] ?? engineRegistry?.engine(named: "Offline (en→vi)")) as? OfflineTranslator,
           let offlineResult = await offlineEngine.tryTranslateResult(text: text, from: from, to: to)
        {
            return offlineResult
        }

        let selectedEngine = customEngines?[activeEngineName] ?? engineRegistry?.engine(named: activeEngineName)
        guard let engine = selectedEngine else {
            throw NSError(domain: "TranslationManager", code: 404, userInfo: [NSLocalizedDescriptionKey: "Selected engine not found"])
        }

        return try await engine.translate(text: text, from: from, to: to)
    }

    public func detectLanguage(of text: String) -> (from: Language, to: Language) {
        if let detected = languageDetector.detect(text: text) {
            let target: Language = if detected == .vietnamese {
                (targetLanguage == .vietnamese) ? .english : targetLanguage
            } else if detected == .english {
                (targetLanguage == .english) ? .vietnamese : targetLanguage
            } else if detected == .chinese {
                (targetLanguage == .chinese) ? .vietnamese : targetLanguage
            } else {
                targetLanguage
            }
            return (detected, target)
        }

        let viPattern = "[àáảãạăắằẳẵặâấầẩẫậèéẻẽẹêếềểễệđìíỉĩịòóỏõọôốồổỗộơớờởỡợùúủũụưứừửữựỳýỷỹỵ"
            + "ÀÁẢÃẠĂẮẰẲẴẶÂẤẦẨẪẬÈÉẺẼẸÊẾỀỂỄỆĐÌÍỈĨỊÒÓỎÕỌÔỐỒỔỖỘƠỚỜỞỠỢÙÚỦŨỤƯỨỪỬỮỰỲÝỶỸỴ]"
        if text.range(of: viPattern, options: .regularExpression) != nil {
            return (.vietnamese, .english)
        } else {
            return (.english, .vietnamese)
        }
    }

    public func swapLanguages() {
        let oldSource = sourceLanguage
        sourceLanguage = targetLanguage
        targetLanguage = oldSource
        autoDetectLanguage = false
    }
}
