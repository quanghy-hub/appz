@testable import AppzTranslation
import Foundation
import XCTest

final class TranslationEngineRegistryTests: XCTestCase {
    @MainActor
    func testAvailableEngineNamesFollowsStableExplicitOrder() {
        let registry = TranslationEngineRegistry(youdaoAppId: "testId", youdaoAppKey: "testKey")
        let names = registry.availableEngineNames

        // Requirement: Google Translate, MyMemory, Youdao, then the rest alphabetically
        let expectedNames = [
            "Google Translate",
            "MyMemory Translate",
            "Youdao Translate",
            "Offline (en→vi)"
        ]

        XCTAssertEqual(names, expectedNames)
    }

    @MainActor
    func testContainsAndEngineLookup() {
        let registry = TranslationEngineRegistry(youdaoAppId: "testId", youdaoAppKey: "testKey")
        XCTAssertTrue(registry.contains("Google Translate"))
        XCTAssertTrue(registry.contains("MyMemory Translate"))
        XCTAssertTrue(registry.contains("Youdao Translate"))
        XCTAssertTrue(registry.contains("Offline (en→vi)"))
        XCTAssertFalse(registry.contains("Nonexistent"))

        XCTAssertNotNil(registry.engine(named: "Google Translate"))
        XCTAssertNotNil(registry.engine(named: "MyMemory Translate"))
        XCTAssertNotNil(registry.engine(named: "Youdao Translate"))
        XCTAssertNotNil(registry.engine(named: "Offline (en→vi)"))
        XCTAssertNil(registry.engine(named: "Nonexistent"))
    }

    @MainActor
    func testUpdateYoudaoCredentials() {
        let registry = TranslationEngineRegistry(youdaoAppId: "", youdaoAppKey: "")
        registry.updateYoudaoCredentials(appId: "newAppId", appKey: "newAppKey")
        let youdao = registry.engine(named: "Youdao Translate") as? YoudaoTranslator
        XCTAssertNotNil(youdao)
    }

    @MainActor
    func testCustomEnginesSortedAlphabeticallyAfterPreferredEngines() {
        let registry = TranslationEngineRegistry(youdaoAppId: "testId", youdaoAppKey: "testKey")
        registry.register(engine: MockTranslationEngine(name: "Zeta Engine"))
        registry.register(engine: MockTranslationEngine(name: "Alpha Engine"))

        let expectedNames = [
            "Google Translate",
            "MyMemory Translate",
            "Youdao Translate",
            "Alpha Engine",
            "Offline (en→vi)",
            "Zeta Engine"
        ]

        XCTAssertEqual(registry.availableEngineNames, expectedNames)
    }
}
