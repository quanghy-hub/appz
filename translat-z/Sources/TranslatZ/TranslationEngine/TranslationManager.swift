import ApplicationServices
import AppzPermissions
import AppzTranslation
import Combine
import Foundation

@MainActor
public class TranslationManager: ObservableObject {
    /// NSError-style domain used for failures raised by the manager itself.
    static let failureDomain = "TranslationManager"

    private let settingsStore: TranslationSettingsStore
    private let engineRegistry: TranslationEngineRegistry
    private let offlineEngine: TranslationEngine
    private let languageDetector: LanguageDetector
    private let retryPolicy: TranslationRetryPolicy
    private let fallbackPolicy: TranslationFallbackPolicy
    private let retrySleeper: TranslationRetrier.Sleeper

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
            engineRegistry.updateYoudaoCredentials(appId: youdaoAppId, appKey: youdaoAppKey)
        }
    }

    @Published var youdaoAppKey: String {
        didSet {
            settingsStore.saveYoudaoAppKey(youdaoAppKey)
            engineRegistry.updateYoudaoCredentials(appId: youdaoAppId, appKey: youdaoAppKey)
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
        }
    }

    @Published var hasAccessibilityAccess: Bool = false

    public func checkAccessibilityAccess() {
        hasAccessibilityAccess = MacPermissionType.accessibility.isGranted
    }

    public convenience init() {
        self.init(
            defaults: RuntimeEnvironment.defaultUserDefaults,
            credentialStore: .shared,
            engineRegistry: nil,
            engines: nil,
            languageDetector: LanguageDetector()
        )
    }

    init(
        defaults: UserDefaults = RuntimeEnvironment.defaultUserDefaults,
        credentialStore: TranslationCredentialStore = .shared,
        engineRegistry: TranslationEngineRegistry? = nil,
        engines: [TranslationEngine]? = nil,
        languageDetector: LanguageDetector = LanguageDetector(),
        retryPolicy: TranslationRetryPolicy = .default,
        fallbackPolicy: TranslationFallbackPolicy = .default,
        retrySleeper: @escaping TranslationRetrier.Sleeper = { try await Task.sleep(for: $0) }
    ) {
        let store = TranslationSettingsStore(defaults: defaults, credentialStore: credentialStore)
        settingsStore = store
        self.languageDetector = languageDetector
        self.retryPolicy = retryPolicy
        self.fallbackPolicy = fallbackPolicy
        self.retrySleeper = retrySleeper

        let settings = store.load()

        if let engines {
            self.engineRegistry = TranslationEngineRegistry(engines: engines)
        } else if let engineRegistry {
            self.engineRegistry = engineRegistry
        } else {
            self.engineRegistry = TranslationEngineRegistry(
                youdaoAppId: settings.youdaoAppId,
                youdaoAppKey: settings.youdaoAppKey
            )
        }

        activeEngineName = settings.activeEngineName
        sourceLanguage = settings.sourceLanguage
        targetLanguage = settings.targetLanguage
        youdaoAppId = settings.youdaoAppId
        youdaoAppKey = settings.youdaoAppKey
        autoDetectLanguage = settings.autoDetectLanguage
        offlineTranslationEnabled = settings.offlineTranslationEnabled
        offlineEngine = self.engineRegistry.offlineEngine ?? OfflineTranslator()
        store.migrateLegacyYoudaoCredentials(
            appId: settings.youdaoAppId,
            appKey: settings.youdaoAppKey
        )

        if !self.engineRegistry.contains(activeEngineName) {
            activeEngineName = self.engineRegistry.availableEngineNames.first ?? "Google Translate"
        }

        checkAccessibilityAccess()
    }

    public var availableEngines: [String] {
        engineRegistry.availableEngineNames
    }

    /// Exercises the Youdao engine with the currently saved credentials.
    /// Used by the API settings tab's explicit "Test connection" action; it does not change
    /// the active engine or the user's language pair.
    public func testYoudaoConnection() async throws -> TranslationResult {
        guard let engine = engineRegistry.engine(named: "Youdao Translate") else {
            throw TranslationEngineError.makeConfiguration(
                engine: "Youdao Translate",
                domain: Self.failureDomain,
                detail: L10n.string("error.youdaoUnavailable"),
                code: 404
            ).enrichedForDisplay()
        }
        return try await attempt(engine, text: "Hello", from: .english, to: .vietnamese)
    }

    /// Translates `text` using the active engine, honouring the explicit fallback policy.
    ///
    /// - Throws: `TranslationEngineError` for every failure; `kind` tells the caller whether it
    ///   was a transient engine problem, a credential/configuration problem, or unsupported content.
    ///   The thrown error's message already contains the actionable next step.
    public func translate(text: String) async throws -> TranslationResult {
        // Resolve the engine first: a missing/unavailable engine is a configuration problem
        // that must be reported regardless of the text being translated.
        guard let primaryEngine = engineRegistry.engine(named: activeEngineName) else {
            throw TranslationEngineError.makeConfiguration(
                engine: activeEngineName,
                domain: Self.failureDomain,
                detail: L10n.format("error.engineUnavailable %@", activeEngineName),
                code: 404
            ).enrichedForDisplay()
        }

        let pair = try resolveTranslationLanguages(for: text)

        if offlineTranslationEnabled, primaryEngine.identifier != .offline {
            do {
                return try await offlineEngine.translate(text: text, from: pair.from, to: pair.to)
            } catch OfflineTranslationError.notAvailable, OfflineTranslationError.pairNotSupported {
                // Not in the phrasebook -> continue with the configured engines.
            }
        }

        let includeOffline = fallbackPolicy.isEnabled && fallbackPolicy.allowsOfflineFallback
        let candidates = [primaryEngine] + engineRegistry.fallbackCandidates(
            excluding: primaryEngine.name,
            from: pair.from,
            to: pair.to,
            includeOffline: includeOffline
        )

        var firstFailure: TranslationEngineError?
        for (index, engine) in candidates.enumerated() {
            do {
                let result = try await attempt(engine, text: text, from: pair.from, to: pair.to)
                return result.withFallbackContext(
                    failedEngine: firstFailure?.engine,
                    reason: firstFailure?.message,
                    usedEngine: index > 0 ? engine.name : nil
                )
            } catch let error as TranslationEngineError {
                if error.kind == .cancelled {
                    throw error
                }
                if firstFailure == nil {
                    firstFailure = error
                }
                let hasNextCandidate = index < candidates.count - 1
                guard hasNextCandidate, fallbackPolicy.allowsFallback(after: error) else {
                    throw error.enrichedForDisplay()
                }
            }
        }

        if let firstFailure {
            throw firstFailure.enrichedForDisplay()
        }
        throw TranslationEngineError.makeConfiguration(
            engine: activeEngineName,
            domain: Self.failureDomain,
            detail: L10n.format("error.engineUnavailable %@", activeEngineName),
            code: 404
        )
    }

    /// One engine attempt with bounded retries for transient failures.
    private func attempt(
        _ engine: TranslationEngine,
        text: String,
        from: Language,
        to: Language
    ) async throws -> TranslationResult {
        let name = engine.name
        let domain = engine.failureDomain
        let retrier = TranslationRetrier(policy: retryPolicy, sleeper: retrySleeper)
        return try await retrier.run {
            do {
                return try await engine.translate(text: text, from: from, to: to)
            } catch let error as TranslationEngineError {
                throw error
            } catch let offlineError as OfflineTranslationError {
                throw offlineError.engineError(engine: name, domain: domain)
            } catch is CancellationError {
                throw TranslationEngineError.makeCancelled(engine: name, domain: domain)
            } catch let urlError as URLError {
                throw TranslationEngineError.makeTransportFailure(urlError, engine: name, domain: domain)
            }
        }
    }

    /// Resolves the language pair for `text`.
    ///
    /// Auto-detect uses the detected source language and never silently coerces an unknown
    /// language into English → Vietnamese; unsupported or undetectable text throws
    /// `TranslationEngineError.unsupportedLanguage`.
    public func resolveTranslationLanguages(for text: String) throws -> (from: Language, to: Language) {
        guard autoDetectLanguage else {
            return (sourceLanguage, targetLanguage)
        }

        guard let detected = languageDetector.detectLanguage(of: text) else {
            let detectedCode = languageDetector.detectLanguageCode(of: text)
            let detail = if let detectedCode {
                L10n.format("error.languageUnsupported %@", detectedCode)
            } else {
                L10n.string("error.languageUndetected")
            }
            throw TranslationEngineError.makeUnsupportedLanguage(
                engine: activeEngineName,
                domain: Self.failureDomain,
                detail: detail,
                code: 415
            )
        }

        return (detected, resolvedTarget(for: detected))
    }

    /// Non-throwing convenience used by the UI. Falls back to the configured pair when the
    /// language can't be detected; `translate(text:)` throws instead of translating blindly.
    public func detectLanguage(of text: String) -> (from: Language, to: Language) {
        (try? resolveTranslationLanguages(for: text)) ?? (sourceLanguage, targetLanguage)
    }

    private func resolvedTarget(for detected: Language) -> Language {
        guard detected == targetLanguage else { return targetLanguage }
        // Avoid a no-op translation: pick a sensible fallback target.
        return detected == .vietnamese ? .english : .vietnamese
    }

    public func swapLanguages() {
        let oldSource = sourceLanguage
        sourceLanguage = targetLanguage
        targetLanguage = oldSource
        autoDetectLanguage = false
    }
}

private extension TranslationResult {
    /// Annotates the result when a fallback engine answered instead of the active one.
    func withFallbackContext(failedEngine: String?, reason: String?, usedEngine: String?) -> TranslationResult {
        guard let failedEngine, let usedEngine else {
            return self
        }
        var result = self
        let detail = reason.map { " (\($0))" } ?? ""
        result.fallbackNotice = L10n.format(
            "engine.fallbackNotice %@ %@ %@",
            failedEngine,
            detail,
            usedEngine
        )
        return result
    }
}
