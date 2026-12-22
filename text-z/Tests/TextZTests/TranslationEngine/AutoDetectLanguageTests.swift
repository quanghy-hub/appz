import AppzKitTestSupport
import AppzTranslation
import Foundation
import XCTest

/// Auto-detect must use the detected source language and must never coerce an
/// unsupported/undetectable language into English → Vietnamese.
@MainActor
final class AutoDetectLanguageTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var credentialStore: TranslationCredentialStore!
    private var engine: ScriptedTranslationEngine!
    private var manager: TranslationManager!

    override func setUp() {
        super.setUp()
        suiteName = "test.autodetect.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        credentialStore = TranslationCredentialStore(service: suiteName, backend: InMemorySecretBackend())
        engine = ScriptedTranslationEngine(name: "Recording Engine")
        manager = TranslationManager(
            defaults: defaults,
            credentialStore: credentialStore,
            engines: [engine],
            retryPolicy: .none
        )
        manager.activeEngineName = "Recording Engine"
        manager.autoDetectLanguage = true
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        credentialStore = nil
        engine = nil
        manager = nil
        super.tearDown()
    }

    // MARK: Detected source is used

    func testChineseTextUsesDetectedChineseSource() async throws {
        manager.targetLanguage = .vietnamese
        let result = try await manager.translate(text: "你好世界")

        XCTAssertEqual(result.sourceLanguage, .chinese)
        XCTAssertEqual(result.targetLanguage, .vietnamese)
        XCTAssertEqual(engine.receivedPairs.first?.from, .chinese)
        XCTAssertEqual(engine.receivedPairs.first?.to, .vietnamese)
    }

    func testVietnameseTextUsesDetectedVietnameseSource() async throws {
        manager.targetLanguage = .english
        let result = try await manager.translate(text: "Xin chào bạn")

        XCTAssertEqual(result.sourceLanguage, .vietnamese)
        XCTAssertEqual(result.targetLanguage, .english)
    }

    func testEnglishTextUsesDetectedEnglishSource() async throws {
        manager.targetLanguage = .vietnamese
        let result = try await manager.translate(text: "Hello there, how are you?")

        XCTAssertEqual(result.sourceLanguage, .english)
        XCTAssertEqual(result.targetLanguage, .vietnamese)
    }

    func testDetectedSourceEqualToTargetFallsBackToTheOtherLanguage() async throws {
        manager.targetLanguage = .vietnamese
        let result = try await manager.translate(text: "Xin chào bạn")

        XCTAssertEqual(result.sourceLanguage, .vietnamese)
        XCTAssertEqual(result.targetLanguage, .english, "A no-op pair must be avoided")
    }

    // MARK: Unsupported languages fail instead of being coerced

    func testJapaneseTextThrowsUnsupportedLanguageAndNeverCallsTheEngine() async {
        manager.targetLanguage = .vietnamese
        do {
            _ = try await manager.translate(text: "こんにちは世界")
            XCTFail("Japanese must not be coerced into en→vi")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .unsupportedLanguage)
            XCTAssertFalse(error.isRetryable)
            XCTAssertEqual(error.details.code, 415)
            XCTAssertEqual(engine.translateCallCount, 0)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testUndetectableTextThrowsUnsupportedLanguage() async {
        manager.targetLanguage = .vietnamese
        do {
            _ = try await manager.translate(text: "12345 !!! ???")
            XCTFail("Undetectable text must not be coerced into en→vi")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .unsupportedLanguage)
            XCTAssertEqual(engine.translateCallCount, 0)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testUnsupportedLanguageErrorIsActionable() {
        manager.targetLanguage = .vietnamese
        XCTAssertThrowsError(try manager.resolveTranslationLanguages(for: "こんにちは世界")) { error in
            guard let error = error as? TranslationEngineError else {
                return XCTFail("Unexpected error type: \(error)")
            }
            XCTAssertEqual(error.kind, .unsupportedLanguage)
            XCTAssertTrue(error.userFacingMessage.contains("ja"), "The detected language should be reported")
            XCTAssertNotNil(error.recoverySuggestion)
        }
    }

    // MARK: Explicit languages bypass detection

    func testAutoDetectDisabledUsesConfiguredPair() async throws {
        manager.autoDetectLanguage = false
        manager.sourceLanguage = .chinese
        manager.targetLanguage = .english

        let result = try await manager.translate(text: "你好世界")

        XCTAssertEqual(result.sourceLanguage, .chinese)
        XCTAssertEqual(result.targetLanguage, .english)
    }

    func testResolveTranslationLanguagesMatchesDetectLanguageHelper() throws {
        manager.targetLanguage = .vietnamese
        let resolved = try manager.resolveTranslationLanguages(for: "你好世界")
        let helper = manager.detectLanguage(of: "你好世界")

        XCTAssertEqual(resolved.from, helper.from)
        XCTAssertEqual(resolved.to, helper.to)
    }
}
