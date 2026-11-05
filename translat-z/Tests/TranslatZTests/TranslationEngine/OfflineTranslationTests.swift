import Foundation
import XCTest

// MARK: - OfflinePhrasebook exact-match tests

final class OfflinePhrasebookTests: XCTestCase {
    // MARK: Direct matches

    func testKnownPhraseEnToVi() {
        XCTAssertEqual(OfflinePhrasebook.translate("hello world"), "xin chào thế giới")
        XCTAssertEqual(OfflinePhrasebook.translate("Hello World"), "xin chào thế giới")
        XCTAssertEqual(OfflinePhrasebook.translate("  thank you  "), "cảm ơn")
        XCTAssertEqual(OfflinePhrasebook.translate("yes"), "vâng")
        XCTAssertEqual(OfflinePhrasebook.translate("no"), "không")
        XCTAssertEqual(OfflinePhrasebook.translate("hello"), "xin chào")
        XCTAssertEqual(OfflinePhrasebook.translate("goodbye"), "tạm biệt")
        XCTAssertEqual(OfflinePhrasebook.translate("i love you"), "tôi yêu bạn")
    }

    func testTrailingPunctuationStripping() {
        XCTAssertEqual(OfflinePhrasebook.translate("hello!"), "xin chào")
        XCTAssertEqual(OfflinePhrasebook.translate("Hello World..."), "xin chào thế giới")
        XCTAssertEqual(OfflinePhrasebook.translate("Thank you?!"), "cảm ơn")
        // "?" at end of known phrase "what is your name?" — normalize strips trailing "?" then lookup key contains "?"
        // The stored key is "what is your name?" so after strip of trailing "?" we get "what is your name"
        // but normalize only strips trailing *punctuation* characters one at a time.
        // Key in dict is "what is your name?" — normalized key = "what is your name?"
        // Input "What is your name?" → normalized → "what is your name?" ✓
        XCTAssertEqual(OfflinePhrasebook.translate("What is your name?"), "bạn tên là gì?")
    }

    // MARK: Bidirectional

    func testBidirectionalTranslation() {
        XCTAssertEqual(OfflinePhrasebook.translate("hello", from: .english, to: .vietnamese), "xin chào")
        XCTAssertEqual(OfflinePhrasebook.translate("xin chào", from: .vietnamese, to: .english), "hello")
        XCTAssertEqual(OfflinePhrasebook.translate("xin chào thế giới!", from: .vietnamese, to: .english), "hello world")
    }

    // MARK: Unsupported pairs → nil

    func testUnsupportedPairReturnsNil() {
        XCTAssertNil(OfflinePhrasebook.translate("hello", from: .english, to: .chinese))
        XCTAssertNil(OfflinePhrasebook.translate("hello", from: .chinese, to: .english))
    }

    // MARK: Exact-only: no word-by-word fallback (regression for mixed-language bug)

    func testNoWordByWordFallback() {
        XCTAssertNil(OfflinePhrasebook.translate("i love this software"))
        XCTAssertNil(OfflinePhrasebook.translate("hello friend"))
        XCTAssertNil(OfflinePhrasebook.translate("completely unknown phrase xyz"))
        XCTAssertNil(OfflinePhrasebook.translate(""))
        XCTAssertNil(OfflinePhrasebook.translate("   "))
    }

    // MARK: isPairSupported

    func testIsPairSupported() {
        XCTAssertTrue(OfflinePhrasebook.isPairSupported(source: .english, target: .vietnamese))
        XCTAssertTrue(OfflinePhrasebook.isPairSupported(source: .vietnamese, target: .english))
        XCTAssertFalse(OfflinePhrasebook.isPairSupported(source: .english, target: .chinese))
        XCTAssertFalse(OfflinePhrasebook.isPairSupported(source: .chinese, target: .vietnamese))
    }
}

// MARK: - OfflineTranslator tests

@MainActor
final class OfflineTranslatorTests: XCTestCase {
    func testExactMatchReturnsResult() async throws {
        let translator = OfflineTranslator()
        XCTAssertEqual(translator.name, "Offline phrasebook")

        let result = try await translator.translate(text: "Hello world!", from: .english, to: .vietnamese)
        XCTAssertEqual(result.text, "xin chào thế giới")
        XCTAssertEqual(result.engineName, "Offline phrasebook")
        XCTAssertEqual(result.sourceLanguage, .english)
        XCTAssertEqual(result.targetLanguage, .vietnamese)
        XCTAssertEqual(result.sourceText, "Hello world!")
    }

    func testUnknownPhraseThrowsNotAvailable() async {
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

    func testUnsupportedPairThrowsPairNotSupported() async {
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

    func testEmptyTextReturnsEmptyResult() async throws {
        let translator = OfflineTranslator()
        let result = try await translator.translate(text: "   ", from: .english, to: .vietnamese)
        XCTAssertEqual(result.text, "")
    }

    func testTryTranslateResultHit() {
        let translator = OfflineTranslator()
        let hit = translator.tryTranslateResult(text: "Thank you!", from: .english, to: .vietnamese)
        XCTAssertNotNil(hit)
        XCTAssertEqual(hit?.text, "cảm ơn")
        XCTAssertEqual(hit?.engineName, "Offline phrasebook")
    }

    func testTryTranslateResultMiss() {
        let translator = OfflineTranslator()
        let miss = translator.tryTranslateResult(text: "Unknown text here", from: .english, to: .vietnamese)
        XCTAssertNil(miss)
    }

    func testTryTranslateResultUnsupportedPair() {
        let translator = OfflineTranslator()
        let miss = translator.tryTranslateResult(text: "hello", from: .english, to: .chinese)
        XCTAssertNil(miss)
    }

    func testTryTranslateResultEmptyText() {
        let translator = OfflineTranslator()
        let miss = translator.tryTranslateResult(text: "", from: .english, to: .vietnamese)
        XCTAssertNil(miss)
    }
}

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

// MARK: - OfflineModelCleaner tests

final class OfflineModelCleanerTests: XCTestCase {
    private var tempDir: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OfflineModelCleanerTests_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        suiteName = "test.cleaner.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        tempDir = nil
        super.tearDown()
    }

    private func makeCleaner() -> OfflineModelCleaner {
        OfflineModelCleaner(storageDirectory: tempDir, defaults: defaults)
    }

    private func createFile(_ name: String) throws {
        let url = tempDir.appendingPathComponent(name)
        try Data("legacy content".utf8).write(to: url)
    }

    // MARK: Tests

    func testRemovesAllLegacyFiles() throws {
        for name in OfflineModelCleaner.legacyFileNames {
            try createFile(name)
        }
        let cleaner = makeCleaner()
        let removed = cleaner.run()
        XCTAssertEqual(Set(removed), Set(OfflineModelCleaner.legacyFileNames))
        for name in OfflineModelCleaner.legacyFileNames {
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: tempDir.appendingPathComponent(name).path),
                "File \(name) should have been deleted"
            )
        }
    }

    func testRemovesOnlyLegacyFiles() throws {
        try createFile("engine.glue")
        try createFile("important_user_file.bin")
        let cleaner = makeCleaner()
        let removed = cleaner.run()
        XCTAssertEqual(removed, ["engine.glue"])
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("important_user_file.bin").path),
            "Non-legacy file must not be deleted"
        )
    }

    func testNoFilesIsNoop() {
        let cleaner = makeCleaner()
        let removed = cleaner.run()
        XCTAssertTrue(removed.isEmpty)
    }

    func testRunIfNeededRunsOnce() throws {
        try createFile("engine.wasm")
        let cleaner = makeCleaner()

        cleaner.runIfNeeded()
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("engine.wasm").path))

        // Recreate the file; second call should be a no-op
        try createFile("engine.wasm")
        cleaner.runIfNeeded()
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("engine.wasm").path),
            "Second runIfNeeded must be a no-op after flag is set"
        )
    }

    func testRunIfNeededSetsFlag() {
        let cleaner = makeCleaner()
        XCTAssertFalse(defaults.bool(forKey: OfflineModelCleaner.defaultsKey))
        cleaner.runIfNeeded()
        XCTAssertTrue(defaults.bool(forKey: OfflineModelCleaner.defaultsKey))
    }

    func testLegacyFileNamesHasExpectedCount() {
        // Guard the exact list; changing it accidentally would be dangerous
        XCTAssertEqual(OfflineModelCleaner.legacyFileNames.count, 5)
        XCTAssertTrue(OfflineModelCleaner.legacyFileNames.contains("engine.glue"))
        XCTAssertTrue(OfflineModelCleaner.legacyFileNames.contains("engine.wasm"))
        XCTAssertTrue(OfflineModelCleaner.legacyFileNames.contains("en-vi_model"))
        XCTAssertTrue(OfflineModelCleaner.legacyFileNames.contains("en-vi_lex"))
        XCTAssertTrue(OfflineModelCleaner.legacyFileNames.contains("en-vi_vocab"))
    }

    func testPartialSetOfFilesRemoved() throws {
        try createFile("en-vi_model")
        try createFile("en-vi_vocab")
        let cleaner = makeCleaner()
        let removed = cleaner.run()
        XCTAssertEqual(Set(removed), ["en-vi_model", "en-vi_vocab"])
    }

    func testRunIsIdempotent() throws {
        try createFile("engine.glue")
        let cleaner = makeCleaner()
        let first = cleaner.run()
        XCTAssertEqual(first, ["engine.glue"])
        let second = cleaner.run()
        XCTAssertTrue(second.isEmpty, "Second run should find nothing to remove")
    }
}
