import AppzKitTestSupport
import AppzTranslation
import Foundation
import XCTest

/// Test double that records calls and can fail with scripted typed errors.
@MainActor
final class ScriptedTranslationEngine: TranslationEngine {
    let name: String
    let identifier: TranslationEngineIdentifier
    var failureDomain: String {
        name
    }

    var isOffline: Bool {
        identifier == .offline
    }

    /// Errors thrown by the next attempts, in order; once consumed the engine succeeds.
    var scriptedErrors: [TranslationEngineError] = []
    /// Error that keeps failing on every attempt.
    var persistentError: TranslationEngineError?
    var translatedText = "ok"
    var supportsAllPairs = true

    private(set) var translateCallCount = 0
    private(set) var receivedPairs: [(from: Language, to: Language)] = []

    init(name: String, identifier: TranslationEngineIdentifier = .custom) {
        self.name = name
        self.identifier = identifier
    }

    func supports(from: Language, to: Language) -> Bool {
        supportsAllPairs && from != to
    }

    func translate(text: String, from: Language, to: Language) async throws -> TranslationResult {
        translateCallCount += 1
        receivedPairs.append((from, to))
        if let persistentError {
            throw persistentError
        }
        if !scriptedErrors.isEmpty {
            throw scriptedErrors.removeFirst()
        }
        return TranslationResult(
            text: translatedText,
            sourceText: text,
            sourceLanguage: from,
            targetLanguage: to,
            engineName: name
        )
    }
}

@MainActor
final class TranslationManagerFallbackTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var credentialStore: TranslationCredentialStore!

    override func setUp() {
        super.setUp()
        suiteName = "test.manager.fallback.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        credentialStore = TranslationCredentialStore(service: suiteName, backend: InMemorySecretBackend())
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        credentialStore = nil
        super.tearDown()
    }

    private func makeManager(
        engines: [TranslationEngine],
        active: String,
        retryPolicy: TranslationRetryPolicy = .default,
        fallbackPolicy: TranslationFallbackPolicy = .default,
        sleeper: @escaping TranslationRetrier.Sleeper = { _ in }
    ) -> TranslationManager {
        let manager = TranslationManager(
            defaults: defaults,
            credentialStore: credentialStore,
            engines: engines,
            retryPolicy: retryPolicy,
            fallbackPolicy: fallbackPolicy,
            retrySleeper: sleeper
        )
        manager.autoDetectLanguage = false
        manager.sourceLanguage = .english
        manager.targetLanguage = .vietnamese
        manager.activeEngineName = active
        return manager
    }

    private func youdaoAuthError() -> TranslationEngineError {
        .makeAuthenticationFailure(
            engine: "Youdao Translate",
            domain: "YoudaoTranslator",
            detail: "Youdao API error 108: invalid App ID.",
            code: 500
        )
    }

    private func transientError(engine: String = "Google Translate", status: Int = 503) -> TranslationEngineError {
        .makeHTTPFailure(status: status, engine: engine, domain: engine.filter { !$0.isWhitespace })
    }

    // MARK: Youdao auth failure -> another configured engine

    func testYoudaoAuthFailureFallsBackToAnotherConfiguredEngine() async throws {
        let youdao = ScriptedTranslationEngine(name: "Youdao Translate", identifier: .youdao)
        youdao.persistentError = youdaoAuthError()
        let google = ScriptedTranslationEngine(name: "Google Translate", identifier: .google)
        google.translatedText = "Xin chào"

        let manager = makeManager(engines: [google, youdao], active: "Youdao Translate")
        let result = try await manager.translate(text: "Hello")

        XCTAssertEqual(result.engineName, "Google Translate")
        XCTAssertEqual(result.text, "Xin chào")
        XCTAssertEqual(youdao.translateCallCount, 1, "Auth failures are not retried")
        XCTAssertEqual(google.translateCallCount, 1)
        let notice = try XCTUnwrap(result.fallbackNotice)
        let expectedNotice = L10n.format("engine.fallbackNotice %@ %@ %@", "Youdao Translate", " (Youdao API error 108: invalid App ID.)", "Google Translate")
        XCTAssertEqual(notice, expectedNotice)
    }

    func testAuthFailureWithoutUsableFallbackSurfacesTypedError() async {
        let youdao = ScriptedTranslationEngine(name: "Youdao Translate", identifier: .youdao)
        youdao.persistentError = youdaoAuthError()

        let manager = makeManager(engines: [youdao], active: "Youdao Translate")
        do {
            _ = try await manager.translate(text: "Hello")
            XCTFail("Expected an authentication failure")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .authentication)
            XCTAssertTrue(error.isConfigurationProblem == false)
            XCTAssertTrue(
                error.localizedDescription.contains("Settings"),
                "Message must tell the user where to fix the credentials: \(error.localizedDescription)"
            )
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: Retry then fallback

    func testTransientFailureIsRetriedOnTheSameEngine() async throws {
        let recorder = DurationRecorder()
        let google = ScriptedTranslationEngine(name: "Google Translate", identifier: .google)
        google.scriptedErrors = [transientError(), transientError()]
        let myMemory = ScriptedTranslationEngine(name: "MyMemory Translate", identifier: .myMemory)

        let manager = makeManager(
            engines: [google, myMemory],
            active: "Google Translate",
            sleeper: { duration in recorder.record(duration) }
        )
        let result = try await manager.translate(text: "Hello")

        XCTAssertEqual(result.engineName, "Google Translate")
        XCTAssertEqual(google.translateCallCount, 3, "Two transient failures then a success")
        XCTAssertEqual(myMemory.translateCallCount, 0)
        // Backoff is jittered (±20%): 400ms base, then 800ms base.
        XCTAssertEqual(recorder.durations.count, 2)
        XCTAssertTrue((.milliseconds(320) ... .milliseconds(480)).contains(recorder.durations[0]), "got \(recorder.durations)")
        XCTAssertTrue((.milliseconds(640) ... .milliseconds(960)).contains(recorder.durations[1]), "got \(recorder.durations)")
        XCTAssertNil(result.fallbackNotice)
    }

    func testTransientFailureFallsBackAfterExhaustingRetries() async throws {
        let google = ScriptedTranslationEngine(name: "Google Translate", identifier: .google)
        google.persistentError = transientError()
        let myMemory = ScriptedTranslationEngine(name: "MyMemory Translate", identifier: .myMemory)

        let manager = makeManager(engines: [google, myMemory], active: "Google Translate")
        let result = try await manager.translate(text: "Hello")

        XCTAssertEqual(result.engineName, "MyMemory Translate")
        XCTAssertEqual(google.translateCallCount, TranslationRetryPolicy.default.maxAttempts)
        XCTAssertEqual(myMemory.translateCallCount, 1)
        XCTAssertNotNil(result.fallbackNotice)
    }

    func testRateLimitedFailureIsRetriedThenFallsBack() async throws {
        let google = ScriptedTranslationEngine(name: "Google Translate", identifier: .google)
        google.persistentError = .makeRateLimited(engine: "Google Translate", domain: "GoogleTranslator", detail: "429")
        let myMemory = ScriptedTranslationEngine(name: "MyMemory Translate", identifier: .myMemory)

        let manager = makeManager(engines: [google, myMemory], active: "Google Translate")
        let result = try await manager.translate(text: "Hello")

        XCTAssertEqual(result.engineName, "MyMemory Translate")
        XCTAssertEqual(google.translateCallCount, TranslationRetryPolicy.default.maxAttempts)
    }

    // MARK: Terminal failures

    func testCancellationIsNotRetriedNorFallenBack() async {
        let google = ScriptedTranslationEngine(name: "Google Translate", identifier: .google)
        google.persistentError = .makeCancelled(engine: "Google Translate", domain: "GoogleTranslator")
        let myMemory = ScriptedTranslationEngine(name: "MyMemory Translate", identifier: .myMemory)

        let manager = makeManager(engines: [google, myMemory], active: "Google Translate")
        do {
            _ = try await manager.translate(text: "Hello")
            XCTFail("Expected cancellation")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .cancelled)
            XCTAssertEqual(google.translateCallCount, 1, "Cancellation must not be retried")
            XCTAssertEqual(myMemory.translateCallCount, 0, "Cancellation must not fall back")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testUnsupportedLanguageFailureFallsBackToSupportingEngine() async throws {
        let google = ScriptedTranslationEngine(name: "Google Translate", identifier: .google)
        google.persistentError = .makeUnsupportedLanguage(engine: "Google Translate", domain: "GoogleTranslator", detail: "ja")
        let myMemory = ScriptedTranslationEngine(name: "MyMemory Translate", identifier: .myMemory)

        let manager = makeManager(engines: [google, myMemory], active: "Google Translate")
        // Unsupported-language is engine-specific: with a supporting candidate remaining
        // the chain falls back instead of surfacing the primary's failure.
        let result = try await manager.translate(text: "Hello")
        XCTAssertEqual(result.engineName, "MyMemory Translate")
        XCTAssertEqual(google.translateCallCount, 1)
        XCTAssertEqual(myMemory.translateCallCount, 1)
    }

    func testUnsupportedLanguageSurfacesWhenNoCandidateRemains() async {
        let google = ScriptedTranslationEngine(name: "Google Translate", identifier: .google)
        google.persistentError = .makeUnsupportedLanguage(engine: "Google Translate", domain: "GoogleTranslator", detail: "ja")

        let manager = makeManager(engines: [google], active: "Google Translate")
        do {
            _ = try await manager.translate(text: "Hello")
            XCTFail("Expected unsupportedLanguage")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .unsupportedLanguage)
            XCTAssertEqual(google.translateCallCount, 1)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testFallbackCanBeDisabledByPolicy() async {
        let google = ScriptedTranslationEngine(name: "Google Translate", identifier: .google)
        google.persistentError = transientError()
        let myMemory = ScriptedTranslationEngine(name: "MyMemory Translate", identifier: .myMemory)

        let manager = makeManager(
            engines: [google, myMemory],
            active: "Google Translate",
            fallbackPolicy: .disabled
        )
        do {
            _ = try await manager.translate(text: "Hello")
            XCTFail("Expected the engine failure to surface")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .network)
            XCTAssertEqual(myMemory.translateCallCount, 0)
            XCTAssertEqual(google.translateCallCount, TranslationRetryPolicy.default.maxAttempts)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testFallbackPolicyAllowsEveryKindExceptCancellation() {
        let policy = TranslationFallbackPolicy.default
        for kind in TranslationErrorKind.allCases {
            // Unsupported-language/configuration/text-too-long are fallback-eligible;
            // the manager only surfaces them once no candidate remains.
            let expected = kind != .cancelled
            XCTAssertEqual(
                policy.allowsFallback(after: TranslationEngineError.make(kind: kind)),
                expected,
                "Unexpected fallback decision for \(kind)"
            )
        }
        XCTAssertFalse(TranslationFallbackPolicy.disabled.allowsFallback(after: TranslationEngineError.make(kind: .network)))
    }
}

extension TranslationManagerFallbackTests {
    // MARK: Offline engine participation

    func testOfflineEngineIsUsedForSupportedPairsWhenEnabled() async throws {
        let google = ScriptedTranslationEngine(name: "Google Translate", identifier: .google)
        google.persistentError = transientError()
        let offline = ScriptedTranslationEngine(name: "Offline (en→vi)", identifier: .offline)
        offline.translatedText = "xin chào"

        let manager = makeManager(engines: [google, offline], active: "Google Translate")
        manager.offlineTranslationEnabled = true
        let result = try await manager.translate(text: "Hello")

        XCTAssertEqual(result.engineName, "Offline (en→vi)")
        XCTAssertEqual(offline.translateCallCount, 1)
    }

    func testOfflineEngineIsSkippedForUnsupportedPairs() async {
        let google = ScriptedTranslationEngine(name: "Google Translate", identifier: .google)
        google.persistentError = transientError()
        let offline = ScriptedTranslationEngine(name: "Offline (en→vi)", identifier: .offline)
        offline.supportsAllPairs = false

        let manager = makeManager(engines: [google, offline], active: "Google Translate")
        do {
            _ = try await manager.translate(text: "Hello")
            XCTFail("Expected the engine failure to surface")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .network)
            XCTAssertEqual(offline.translateCallCount, 0, "Offline must not be used for unsupported pairs")
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testOfflineEngineIsExcludedWhenOfflineFallbackIsDisabled() async {
        let google = ScriptedTranslationEngine(name: "Google Translate", identifier: .google)
        google.persistentError = transientError()
        let offline = ScriptedTranslationEngine(name: "Offline (en→vi)", identifier: .offline)

        let manager = makeManager(
            engines: [google, offline],
            active: "Google Translate",
            fallbackPolicy: .onlineOnly
        )
        do {
            _ = try await manager.translate(text: "Hello")
            XCTFail("Expected the engine failure to surface")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .network)
            XCTAssertEqual(offline.translateCallCount, 0)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: Registry ordering

    func testFallbackCandidatesFollowExplicitProviderOrder() {
        let registry = TranslationEngineRegistry(youdaoAppId: "", youdaoAppKey: "")
        let names = registry.fallbackCandidates(
            excluding: "Youdao Translate",
            from: .english,
            to: .vietnamese,
            includeOffline: true
        ).map(\.name)

        XCTAssertEqual(names, ["Google Translate", "MyMemory Translate", "Offline phrasebook"])
    }

    func testFallbackCandidatesExcludeTheActiveEngineAndUnsupportedOffline() {
        let registry = TranslationEngineRegistry(youdaoAppId: "", youdaoAppKey: "")
        let names = registry.fallbackCandidates(
            excluding: "Google Translate",
            from: .chinese,
            to: .english,
            includeOffline: true
        ).map(\.name)

        XCTAssertFalse(names.contains("Google Translate"))
        XCTAssertEqual(names, ["MyMemory Translate", "Youdao Translate"], "Offline only ships en↔vi")
    }

    func testChunkedRespectsUTF8ByteLimitForVietnamese() {
        let text = String(repeating: "Tiếng Việt có dấu rất dài. ", count: 25)
        let chunks = TranslationManager.chunked(text: text, maxLength: 100)
        XCTAssertGreaterThan(chunks.count, 1)
        for chunk in chunks {
            XCTAssertLessThanOrEqual(chunk.utf8.count, 100)
        }
        XCTAssertEqual(chunks.joined(), text)
    }

    func testExhaustedFallbackSurfacesPrimaryFailureInsteadOfLastCandidate() async {
        let primary = ScriptedTranslationEngine(name: "Google Translate", identifier: .google)
        primary.persistentError = .make(kind: .network, engine: "Google Translate", domain: "GoogleTranslator", code: 503, detail: "Primary down")
        let secondary = ScriptedTranslationEngine(name: "MyMemory Translate", identifier: .myMemory)
        secondary.persistentError = .makeUnsupportedLanguage(engine: "MyMemory Translate", domain: "MyMemoryTranslator", detail: "missing")

        let manager = makeManager(engines: [primary, secondary], active: "Google Translate")
        do {
            _ = try await manager.translate(text: "Hello")
            XCTFail("Expected primary error")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.engine, "Google Translate")
            XCTAssertEqual(error.kind, .network)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: Translation cache

    func testRepeatedTranslationIsServedFromCache() async throws {
        let google = ScriptedTranslationEngine(name: "Google Translate", identifier: .google)
        let manager = makeManager(engines: [google], active: "Google Translate")

        _ = try await manager.translate(text: "Hello")
        _ = try await manager.translate(text: "Hello")
        XCTAssertEqual(google.translateCallCount, 1, "Identical repeat must hit the cache, not the engine")

        _ = try await manager.translate(text: "Goodbye")
        XCTAssertEqual(google.translateCallCount, 2, "Different text must miss the cache")
    }
}

/// Thread-safe recorder for the injected retry sleeper.
private final class DurationRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Duration] = []

    var durations: [Duration] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record(_ duration: Duration) {
        lock.lock()
        defer { lock.unlock() }
        storage.append(duration)
    }
}
