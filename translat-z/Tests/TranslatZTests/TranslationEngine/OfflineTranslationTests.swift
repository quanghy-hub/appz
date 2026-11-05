import Foundation
@testable import TranslatZ
import XCTest

@MainActor
final class OfflineTranslationTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var credentialStore: TranslationCredentialStore!

    override func setUp() {
        super.setUp()
        suiteName = "test.offline.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        credentialStore = TranslationCredentialStore(service: suiteName, backend: InMemorySecretBackend())
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        credentialStore = nil
        super.tearDown()
    }

    // MARK: - OfflinePhrasebook Tests

    func testPhrasebookDirectMatches() {
        XCTAssertEqual(OfflinePhrasebook.translate("hello world"), "xin chào thế giới")
        XCTAssertEqual(OfflinePhrasebook.translate("Hello World"), "xin chào thế giới")
        XCTAssertEqual(OfflinePhrasebook.translate("  thank you  "), "cảm ơn")
        XCTAssertEqual(OfflinePhrasebook.translate("yes"), "vâng")
        XCTAssertEqual(OfflinePhrasebook.translate("no"), "không")
    }

    func testPhrasebookTrailingPunctuationStripping() {
        XCTAssertEqual(OfflinePhrasebook.translate("hello!"), "xin chào")
        XCTAssertEqual(OfflinePhrasebook.translate("Hello World..."), "xin chào thế giới")
        XCTAssertEqual(OfflinePhrasebook.translate("Thank you?!"), "cảm ơn")
        XCTAssertEqual(OfflinePhrasebook.translate("What is your name?"), "bạn tên là gì?")
    }

    func testPhrasebookBidirectionalTranslation() {
        // en -> vi
        XCTAssertEqual(OfflinePhrasebook.translate("hello", from: .english, to: .vietnamese), "xin chào")
        // vi -> en
        XCTAssertEqual(OfflinePhrasebook.translate("xin chào", from: .vietnamese, to: .english), "hello")
        XCTAssertEqual(OfflinePhrasebook.translate("xin chào thế giới!", from: .vietnamese, to: .english), "hello world")
    }

    func testPhrasebookRejectsUnsupportedPairs() {
        XCTAssertNil(OfflinePhrasebook.translate("hello", from: .english, to: .chinese))
        XCTAssertNil(OfflinePhrasebook.translate("hello", from: .chinese, to: .english))
    }

    func testPhrasebookRejectsPartialOrUnknownPhrases() {
        XCTAssertNil(OfflinePhrasebook.translate("completely unknown phrase xyz"))
        XCTAssertNil(OfflinePhrasebook.translate("i love this software"))
        XCTAssertNil(OfflinePhrasebook.translate("hello friend"))
        XCTAssertNil(OfflinePhrasebook.translate(""))
        XCTAssertNil(OfflinePhrasebook.translate("   "))
    }

    // MARK: - OfflineTranslator Tests

    func testOfflineTranslatorExactMatch() async throws {
        let translator = OfflineTranslator()
        XCTAssertEqual(translator.name, "Offline phrasebook")

        let result = try await translator.translate(text: "Hello world!", from: .english, to: .vietnamese)
        XCTAssertEqual(result.text, "xin chào thế giới")
        XCTAssertEqual(result.engineName, "Offline phrasebook")
        XCTAssertEqual(result.sourceLanguage, .english)
        XCTAssertEqual(result.targetLanguage, .vietnamese)
    }

    func testOfflineTranslatorThrowsNotAvailableForUnknownPhrase() async {
        let translator = OfflineTranslator()
        do {
            _ = try await translator.translate(text: "Random unknown sentence", from: .english, to: .vietnamese)
            XCTFail("Expected OfflineTranslationError.notAvailable")
        } catch let error as OfflineTranslationError {
            XCTAssertEqual(error, .notAvailable)
            XCTAssertNotNil(error.errorDescription)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testOfflineTranslatorThrowsPairNotSupported() async {
        let translator = OfflineTranslator()
        do {
            _ = try await translator.translate(text: "hello", from: .english, to: .chinese)
            XCTFail("Expected OfflineTranslationError.pairNotSupported")
        } catch let error as OfflineTranslationError {
            XCTAssertEqual(error, .pairNotSupported)
            XCTAssertNotNil(error.errorDescription)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testOfflineTranslatorEmptyText() async throws {
        let translator = OfflineTranslator()
        let result = try await translator.translate(text: "   ", from: .english, to: .vietnamese)
        XCTAssertEqual(result.text, "")
    }

    func testOfflineTranslatorTryTranslateResult() {
        let translator = OfflineTranslator()
        let hit = translator.tryTranslateResult(text: "Thank you!", from: .english, to: .vietnamese)
        XCTAssertNotNil(hit)
        XCTAssertEqual(hit?.text, "cảm ơn")

        let miss = translator.tryTranslateResult(text: "Unknown text here", from: .english, to: .vietnamese)
        XCTAssertNil(miss)
    }

    // MARK: - TranslationManager Integration with Offline Phrasebook

    func testTranslationManagerUsesOfflinePhrasebookOnExactHit() async throws {
        let mockOnline = MockTranslationEngine(name: "Mock Online")
        let manager = TranslationManager(
            defaults: defaults,
            credentialStore: credentialStore,
            engines: [mockOnline]
        )
        manager.offlineTranslationEnabled = true
        manager.autoDetectLanguage = false
        manager.sourceLanguage = .english
        manager.targetLanguage = .vietnamese
        manager.activeEngineName = "Mock Online"

        let result = try await manager.translate(text: "Hello world")
        XCTAssertEqual(result.text, "xin chào thế giới")
        XCTAssertEqual(result.engineName, "Offline phrasebook")
        XCTAssertEqual(mockOnline.translateCallCount, 0)
    }

    func testTranslationManagerFallsBackToOnlineWhenPhrasebookMisses() async throws {
        let mockOnline = MockTranslationEngine(name: "Mock Online")
        mockOnline.stubResult = TranslationResult(
            text: "online translation result",
            sourceText: "This is not in phrasebook",
            sourceLanguage: .english,
            targetLanguage: .vietnamese,
            engineName: "Mock Online"
        )
        let manager = TranslationManager(
            defaults: defaults,
            credentialStore: credentialStore,
            engines: [mockOnline]
        )
        manager.offlineTranslationEnabled = true
        manager.autoDetectLanguage = false
        manager.sourceLanguage = .english
        manager.targetLanguage = .vietnamese
        manager.activeEngineName = "Mock Online"

        let result = try await manager.translate(text: "This is not in phrasebook")
        XCTAssertEqual(result.text, "online translation result")
        XCTAssertEqual(result.engineName, "Mock Online")
        XCTAssertEqual(mockOnline.translateCallCount, 1)
    }

    func testTranslationManagerSkipsOfflineWhenDisabled() async throws {
        let mockOnline = MockTranslationEngine(name: "Mock Online")
        mockOnline.stubResult = TranslationResult(
            text: "online hello",
            sourceText: "hello",
            sourceLanguage: .english,
            targetLanguage: .vietnamese,
            engineName: "Mock Online"
        )
        let manager = TranslationManager(
            defaults: defaults,
            credentialStore: credentialStore,
            engines: [mockOnline]
        )
        manager.offlineTranslationEnabled = false
        manager.autoDetectLanguage = false
        manager.sourceLanguage = .english
        manager.targetLanguage = .vietnamese
        manager.activeEngineName = "Mock Online"

        let result = try await manager.translate(text: "hello")
        XCTAssertEqual(result.text, "online hello")
        XCTAssertEqual(result.engineName, "Mock Online")
        XCTAssertEqual(mockOnline.translateCallCount, 1)
    }
}
