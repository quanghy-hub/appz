import ApplicationServices
import AppzPermissions
import AppzTranslation
import Combine
import Foundation
import OSLog

@MainActor
public class TranslationManager: ObservableObject {
    /// NSError-style domain used for failures raised by the manager itself.
    static let failureDomain = "TranslationManager"
    private static let logger = Logger(subsystem: "TextZ", category: "TranslationManager")

    /// Single length policy for every engine: texts longer than this are split at
    /// sentence/word boundaries and rejoined, never silently truncated mid-word.
    static let maxChunkLength = 450

    private let settingsStore: TranslationSettingsStore
    private let engineRegistry: TranslationEngineRegistry
    private let offlineEngine: TranslationEngine
    private let languageDetector: LanguageDetector
    private let retryPolicy: TranslationRetryPolicy
    private let fallbackPolicy: TranslationFallbackPolicy
    private let retrySleeper: TranslationRetrier.Sleeper
    /// Last credentials that were successfully persisted; the live engine is only ever
    /// updated with these, never with unsaved values.
    private var savedYoudaoAppId = ""
    private var savedYoudaoAppKey = ""

    @Published var activeEngineName: String {
        didSet {
            settingsStore.save(activeEngineName, for: TranslationSettingsStore.Key.activeEngineName)
            if let identifier = TranslationEngineIdentifier(legacyDisplayName: activeEngineName) {
                settingsStore.saveActiveEngineIdentifier(identifier)
            } else {
                settingsStore.removeActiveEngineIdentifier()
            }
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
            guard settingsStore.saveYoudaoAppId(youdaoAppId) else {
                Self.logger.warning("Failed to save Youdao App ID to keychain; keeping previous engine credentials.")
                return
            }
            savedYoudaoAppId = youdaoAppId
            engineRegistry.updateYoudaoCredentials(appId: savedYoudaoAppId, appKey: savedYoudaoAppKey)
        }
    }

    @Published var youdaoAppKey: String {
        didSet {
            guard settingsStore.saveYoudaoAppKey(youdaoAppKey) else {
                Self.logger.warning("Failed to save Youdao App Key to keychain; keeping previous engine credentials.")
                return
            }
            savedYoudaoAppKey = youdaoAppKey
            engineRegistry.updateYoudaoCredentials(appId: savedYoudaoAppId, appKey: savedYoudaoAppKey)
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

        // Resolve the persisted engine by stable identifier first (migrated from the
        // legacy name on load); fall back to the legacy name when it doesn't resolve.
        var resolvedEngineName = settings.activeEngineName
        if let identifier = settings.activeEngineIdentifier,
           let identifierEngine = self.engineRegistry.engine(identifier: identifier),
           self.engineRegistry.engine(named: resolvedEngineName)?.identifier == identifier
                || self.engineRegistry.engine(named: resolvedEngineName) == nil {
            resolvedEngineName = self.engineRegistry.displayName(for: identifier) ?? identifierEngine.name
        }
        activeEngineName = resolvedEngineName
        sourceLanguage = settings.sourceLanguage
        targetLanguage = settings.targetLanguage
        youdaoAppId = settings.youdaoAppId
        youdaoAppKey = settings.youdaoAppKey
        savedYoudaoAppId = settings.youdaoAppId
        savedYoudaoAppKey = settings.youdaoAppKey
        autoDetectLanguage = settings.autoDetectLanguage
        offlineTranslationEnabled = settings.offlineTranslationEnabled
        offlineEngine = self.engineRegistry.offlineEngine ?? OfflineTranslator()
        store.migrateLegacyYoudaoCredentials(
            appId: settings.youdaoAppId,
            appKey: settings.youdaoAppKey
        )

        if engine(forActiveName: activeEngineName) == nil {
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
        guard let primaryEngine = engine(forActiveName: activeEngineName) else {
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

        // Toggle OFF means no phrasebook fallback at all, whatever the policy allows.
        let includeOffline = offlineTranslationEnabled && fallbackPolicy.allowsOfflineFallback
        let candidates = [primaryEngine] + engineRegistry.fallbackCandidates(
            excluding: primaryEngine.name,
            from: pair.from,
            to: pair.to,
            includeOffline: includeOffline
        )

        // One global deadline across the whole chain (all engines, chunks and sleeps).
        let deadline = ContinuousClock.now.advanced(by: retryPolicy.maximumTotalDuration)

        var firstFailure: TranslationEngineError?
        for (index, engine) in candidates.enumerated() {
            if index > 0, ContinuousClock.now >= deadline, let firstFailure {
                throw firstFailure.enrichedForDisplay()
            }
            do {
                let result = try await attempt(engine, text: text, from: pair.from, to: pair.to, deadline: deadline)
                return result.withFallbackContext(
                    failedEngine: firstFailure?.engine,
                    reason: firstFailure?.message,
                    usedEngine: index > 0 ? engine.name : nil
                )
            } catch let error as TranslationEngineError {
                if error.kind == .cancelled {
                    // Enriched like every other kind; still non-retryable.
                    throw error.enrichedForDisplay()
                }
                if firstFailure == nil {
                    firstFailure = error
                }
                // Unsupported/configuration (and every other non-cancelled) failures are
                // fallback-eligible while a supporting candidate remains; they surface
                // as-is only at chain end.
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

    /// Resolves the active engine by stable identifier, falling back to display name.
    private func engine(forActiveName name: String) -> TranslationEngine? {
        if let identifier = engineRegistry.identifier(forEngineNamed: name),
           let engine = engineRegistry.engine(identifier: identifier),
           engine.name == name || engineRegistry.displayName(for: identifier) == name
                || TranslationEngineIdentifier(legacyDisplayName: name) == identifier {
            return engine
        }
        return engineRegistry.engine(named: name)
    }

    /// One engine attempt: long texts are chunked at sentence/word boundaries (single
    /// length policy for every online engine) and the chunk results rejoined; each chunk
    /// gets bounded retries within the shared global deadline.
    private func attempt(
        _ engine: TranslationEngine,
        text: String,
        from: Language,
        to: Language,
        deadline: ContinuousClock.Instant? = nil
    ) async throws -> TranslationResult {
        let chunks = engine.isOffline ? [text] : Self.chunked(text: text, maxLength: Self.maxChunkLength)
        var translatedChunks: [String] = []
        var lastResult: TranslationResult?
        for (index, chunk) in chunks.enumerated() {
            if index > 0, let deadline, ContinuousClock.now >= deadline {
                throw TranslationEngineError.make(
                    kind: .network,
                    engine: engine.name,
                    domain: engine.failureDomain,
                    code: -1,
                    detail: "Translation exceeded its time budget before finishing."
                )
            }
            let result = try await attemptChunk(engine, text: chunk, from: from, to: to, deadline: deadline)
            translatedChunks.append(result.text)
            lastResult = result
        }
        guard let lastResult else {
            throw TranslationEngineError.makeConfiguration(
                engine: engine.name,
                domain: engine.failureDomain,
                detail: "No translation chunks were produced.",
                code: 404
            )
        }
        if chunks.count == 1 {
            return lastResult
        }
        return TranslationResult(
            id: lastResult.id,
            text: Self.joinTranslatedChunks(translatedChunks, sourceChunks: chunks),
            sourceText: text,
            sourceLanguage: from,
            targetLanguage: to,
            engineName: lastResult.engineName,
            fallbackNotice: lastResult.fallbackNotice
        )
    }

    /// Single-chunk engine call with bounded retries for transient failures.
    private func attemptChunk(
        _ engine: TranslationEngine,
        text: String,
        from: Language,
        to: Language,
        deadline: ContinuousClock.Instant?
    ) async throws -> TranslationResult {
        let name = engine.name
        let domain = engine.failureDomain
        let retrier = TranslationRetrier(policy: retryPolicy, sleeper: retrySleeper)
        do {
            return try await retrier.run({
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
            }, deadline: deadline)
        } catch is CancellationError {
            // Cancellation raised while sleeping between retries: enrich like other kinds.
            throw TranslationEngineError.makeCancelled(engine: name, domain: domain).enrichedForDisplay()
        }
    }

    /// Splits `text` into chunks of at most `maxLength` characters at sentence boundaries
    /// (falling back to word boundaries, then a hard cut only when a single word exceeds
    /// the limit). The chunks partition `text` exactly.
    static func chunked(text: String, maxLength: Int) -> [String] {
        guard text.count > maxLength else { return [text] }
        var chunks: [String] = []
        var current = ""
        func flush() {
            if !current.isEmpty { chunks.append(current); current = "" }
        }
        for unit in sentenceUnits(of: text) {
            if unit.count > maxLength {
                flush()
                for piece in splitLongUnit(unit, maxLength: maxLength) {
                    chunks.append(piece)
                }
                continue
            }
            if current.count + unit.count > maxLength {
                flush()
            }
            current += unit
        }
        flush()
        return chunks.isEmpty ? [text] : chunks
    }

    private static func sentenceUnits(of text: String) -> [String] {
        var units: [String] = []
        var start = text.startIndex
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            let isTerminator = character == "." || character == "!" || character == "?"
                || character == "。" || character == "！" || character == "？"
                || character == "\n"
            if isTerminator {
                var end = next
                while end < text.endIndex, text[end] == " " || text[end] == "\t" || text[end] == "\r" {
                    end = text.index(after: end)
                }
                units.append(String(text[start ..< end]))
                start = end
                index = end
                continue
            }
            index = next
        }
        if start < text.endIndex {
            units.append(String(text[start ..< text.endIndex]))
        }
        return units.isEmpty ? [text] : units
    }

    private static func splitLongUnit(_ unit: String, maxLength: Int) -> [String] {
        var pieces: [String] = []
        var remainder = unit
        while remainder.count > maxLength {
            let limitIndex = remainder.index(remainder.startIndex, offsetBy: maxLength)
            let prefix = remainder[..<limitIndex]
            if let boundary = prefix.lastIndex(where: { $0.isWhitespace }), boundary > remainder.startIndex {
                let cut = remainder.index(after: boundary)
                pieces.append(String(remainder[..<cut]))
                remainder = String(remainder[cut...])
            } else {
                pieces.append(String(prefix))
                remainder = String(remainder[limitIndex...])
            }
        }
        if !remainder.isEmpty { pieces.append(remainder) }
        return pieces
    }

    private static func joinTranslatedChunks(_ translated: [String], sourceChunks: [String]) -> String {
        var joined = ""
        for (index, chunk) in translated.enumerated() {
            let core = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !core.isEmpty else { continue }
            joined += core
            guard index < sourceChunks.count - 1 else { break }
            let source = sourceChunks[index]
            let trailingWhitespace = String(source.reversed().prefix { $0.isWhitespace }.reversed())
            joined += trailingWhitespace.isEmpty ? " " : trailingWhitespace
        }
        return joined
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

    /// Deterministic auto-detect target: the configured target, unless that equals the
    /// detected source — then English, unless the detected language is English, then
    /// Vietnamese. This single helper backs both `resolveTranslationLanguages` (engine
    /// path) and `detectLanguage` (UI path), so both always agree on the pair.
    private func resolvedTarget(for detected: Language) -> Language {
        guard detected == targetLanguage else { return targetLanguage }
        return detected == .english ? .vietnamese : .english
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
