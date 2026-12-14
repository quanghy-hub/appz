import AppzTranslation
import AppzKitTestSupport
import Foundation
import XCTest

// MARK: - TranslationManager routing (offline vs online)

@MainActor
final class OfflineManagerRoutingTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var credentialStore: TranslationCredentialStore!

    override func setUp() {
        super.setUp()
        suiteName = "test.offline.routing.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        credentialStore = TranslationCredentialStore(service: suiteName, backend: InMemorySecretBackend())
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        credentialStore = nil
        super.tearDown()
    }

    func testExactHitUsesOfflineNotOnline() async throws {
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
        XCTAssertEqual(mockOnline.translateCallCount, 0, "Online engine must NOT be called on exact phrasebook hit")
    }

    func testPhrasebookMissFallsBackToOnline() async throws {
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
        XCTAssertEqual(mockOnline.translateCallCount, 1, "Online engine must be called when phrasebook misses")
    }

    func testOfflineDisabledAlwaysRoutesOnline() async throws {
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
        XCTAssertEqual(mockOnline.translateCallCount, 1, "When offline disabled, must always use online engine")
    }

    func testUnsupportedPairFallsBackToOnline() async throws {
        let mockOnline = MockTranslationEngine(name: "Mock Online")
        mockOnline.stubResult = TranslationResult(
            text: "chinese online result",
            sourceText: "hello",
            sourceLanguage: .english,
            targetLanguage: .chinese,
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
        manager.targetLanguage = .chinese
        manager.activeEngineName = "Mock Online"

        let result = try await manager.translate(text: "hello")
        XCTAssertEqual(result.engineName, "Mock Online")
        XCTAssertEqual(mockOnline.translateCallCount, 1, "Unsupported pair must fall through to online engine")
    }
}
