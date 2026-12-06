import AppzTranslation
import Foundation
import XCTest

private enum EngineTestError: Error, Equatable {
    case serviceUnavailable
}

@MainActor
final class TranslationManagerRoutingTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var backend: InMemorySecretBackend!
    private var credentialStore: TranslationCredentialStore!

    override func setUp() {
        super.setUp()
        suiteName = "test.manager.routing.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        backend = InMemorySecretBackend()
        credentialStore = TranslationCredentialStore(service: "test.manager.routing.\(UUID().uuidString)", backend: backend)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        backend = nil
        credentialStore = nil
        super.tearDown()
    }

    func testActiveEngineSelection() async throws {
        let engineA = MockTranslationEngine(name: "Engine A")
        let engineB = MockTranslationEngine(name: "Engine B")

        let manager = TranslationManager(
            defaults: defaults,
            credentialStore: credentialStore,
            engines: [engineA, engineB]
        )

        manager.autoDetectLanguage = false
        manager.sourceLanguage = .english
        manager.targetLanguage = .vietnamese

        manager.activeEngineName = "Engine B"
        let resultB = try await manager.translate(text: "Hello")

        XCTAssertEqual(engineB.translateCallCount, 1)
        XCTAssertEqual(engineA.translateCallCount, 0)
        XCTAssertEqual(resultB.engineName, "Engine B")

        manager.activeEngineName = "Engine A"
        let resultA = try await manager.translate(text: "World")

        XCTAssertEqual(engineA.translateCallCount, 1)
        XCTAssertEqual(resultA.engineName, "Engine A")
    }

    func testAutoDetectLanguageRouting() async throws {
        let mockEngine = MockTranslationEngine(name: "MockEngine")
        let manager = TranslationManager(
            defaults: defaults,
            credentialStore: credentialStore,
            engines: [mockEngine]
        )

        manager.autoDetectLanguage = true
        manager.targetLanguage = .vietnamese

        // Vietnamese text -> translates from vi to en
        _ = try await manager.translate(text: "Xin chào bạn")
        let viCall = manager.detectLanguage(of: "Xin chào bạn")
        XCTAssertEqual(viCall.from, .vietnamese)
        XCTAssertEqual(viCall.to, .english)

        // English text -> translates from en to vi
        _ = try await manager.translate(text: "Hello there")
        let enCall = manager.detectLanguage(of: "Hello there")
        XCTAssertEqual(enCall.from, .english)
        XCTAssertEqual(enCall.to, .vietnamese)

        // Chinese text -> translates from zh-CHS to vi
        _ = try await manager.translate(text: "你好世界")
        let zhCall = manager.detectLanguage(of: "你好世界")
        XCTAssertEqual(zhCall.from, .chinese)
        XCTAssertEqual(zhCall.to, .vietnamese)

        // Script not in enum (Japanese) must NOT be coerced into en -> vi.
        do {
            _ = try await manager.translate(text: "こんにちは")
            XCTFail("Japanese must fail with unsupportedLanguage instead of being coerced to en→vi")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .unsupportedLanguage)
            XCTAssertEqual(mockEngine.translateCallCount, 3, "Only the supported samples may reach the engine")
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testEngineFailurePropagatesTypedError() async {
        let mockEngine = MockTranslationEngine(name: "FailingEngine")
        mockEngine.shouldThrow = EngineTestError.serviceUnavailable

        let manager = TranslationManager(
            defaults: defaults,
            credentialStore: credentialStore,
            engines: [mockEngine]
        )

        do {
            _ = try await manager.translate(text: "Any text")
            XCTFail("Expected translate to throw EngineTestError.serviceUnavailable")
        } catch let error as EngineTestError {
            XCTAssertEqual(error, .serviceUnavailable)
        } catch {
            XCTFail("Caught unexpected error: \(error)")
        }
    }

    func testEngineNotFoundThrowsTyped404Error() async {
        let mockEngine = MockTranslationEngine(name: "OnlyEngine")
        let manager = TranslationManager(
            defaults: defaults,
            credentialStore: credentialStore,
            engines: [mockEngine]
        )

        manager.activeEngineName = "NonExistentEngine"

        do {
            _ = try await manager.translate(text: "Test")
            XCTFail("Expected translate to throw 404 error")
        } catch let error as TranslationEngineError {
            XCTAssertEqual(error.kind, .configuration, "A missing engine is a configuration problem")
            XCTAssertTrue(error.isConfigurationProblem)
            XCTAssertEqual(error.details.domain, "TranslationManager")
            XCTAssertEqual(error.details.code, 404)
            XCTAssertEqual(mockEngine.translateCallCount, 0, "A missing engine must not silently use another one")
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testSwapLanguages() {
        let mockEngine = MockTranslationEngine(name: "Engine")
        let manager = TranslationManager(
            defaults: defaults,
            credentialStore: credentialStore,
            engines: [mockEngine]
        )

        manager.sourceLanguage = .english
        manager.targetLanguage = .vietnamese
        manager.autoDetectLanguage = true

        manager.swapLanguages()

        XCTAssertEqual(manager.sourceLanguage, .vietnamese)
        XCTAssertEqual(manager.targetLanguage, .english)
        XCTAssertFalse(manager.autoDetectLanguage)
    }

    func testSettingsPersistenceRoundTrip() {
        let engineA = MockTranslationEngine(name: "Engine A")
        let engineB = MockTranslationEngine(name: "Engine B")

        let manager1 = TranslationManager(
            defaults: defaults,
            credentialStore: credentialStore,
            engines: [engineA, engineB]
        )

        manager1.activeEngineName = "Engine B"
        manager1.sourceLanguage = .chinese
        manager1.targetLanguage = .english
        manager1.youdaoAppId = "test_persisted_app_id"
        manager1.youdaoAppKey = "test_persisted_app_key"
        manager1.autoDetectLanguage = false
        manager1.offlineTranslationEnabled = true

        let manager2 = TranslationManager(
            defaults: defaults,
            credentialStore: credentialStore,
            engines: [engineA, engineB]
        )

        XCTAssertEqual(manager2.activeEngineName, "Engine B")
        XCTAssertEqual(manager2.sourceLanguage, .chinese)
        XCTAssertEqual(manager2.targetLanguage, .english)
        XCTAssertEqual(manager2.youdaoAppId, "test_persisted_app_id")
        XCTAssertEqual(manager2.youdaoAppKey, "test_persisted_app_key")
        XCTAssertFalse(manager2.autoDetectLanguage)
        XCTAssertTrue(manager2.offlineTranslationEnabled)
    }
}
