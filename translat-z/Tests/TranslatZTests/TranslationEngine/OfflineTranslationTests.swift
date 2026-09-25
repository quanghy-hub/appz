@testable import TranslatZ
import XCTest

@MainActor
final class OfflineTranslationTests: XCTestCase {
    func testDownloadPlanHasCorrectKeys() {
        XCTAssertEqual(OfflineDownloadPlan.totalSteps, 5)
        XCTAssertTrue(OfflineDownloadPlan.requiredKeys.contains("engine.glue"))
        XCTAssertTrue(OfflineDownloadPlan.requiredKeys.contains("engine.wasm"))
        XCTAssertTrue(OfflineDownloadPlan.requiredKeys.contains("en-vi:model"))
        XCTAssertTrue(OfflineDownloadPlan.requiredKeys.contains("en-vi:lex"))
        XCTAssertTrue(OfflineDownloadPlan.requiredKeys.contains("en-vi:vocab"))
        XCTAssertEqual(OfflineDownloadPlan.pair.key, "en-vi")
        XCTAssertEqual(OfflineDownloadPlan.pair.modelSha256, "04fa6044593a404c2aa02b3096f203880852df6f8f41e5eb966ed9f2b4366737")
    }

    func testIsPairSupported() throws {
        let store = try OfflineTranslationStore(
            defaults: XCTUnwrap(UserDefaults(suiteName: "test.offline.pair.\(UUID().uuidString)")),
            fileManager: .default,
            urlSession: .shared,
            storageDirectory: temporaryDirectory()
        )
        XCTAssertTrue(store.isPairSupported(source: .english, target: .vietnamese))
        XCTAssertFalse(store.isPairSupported(source: .vietnamese, target: .english))
        XCTAssertFalse(store.isPairSupported(source: .english, target: .chinese))
    }

    func testIsNotReadyWhenEmpty() async throws {
        let store = try OfflineTranslationStore(
            defaults: XCTUnwrap(UserDefaults(suiteName: "test.offline.empty.\(UUID().uuidString)")),
            fileManager: .default,
            urlSession: .shared,
            storageDirectory: temporaryDirectory()
        )
        let ready = await store.isReady()
        XCTAssertFalse(ready)
    }

    func testIsReadyAfterCreatingFiles() async throws {
        let dir = temporaryDirectory()
        let store = try OfflineTranslationStore(
            defaults: XCTUnwrap(UserDefaults(suiteName: "test.offline.ready.\(UUID().uuidString)")),
            fileManager: .default,
            urlSession: .shared,
            storageDirectory: dir
        )
        for key in OfflineDownloadPlan.requiredKeys {
            let safe = key.replacingOccurrences(of: ":", with: "_")
            let url = dir.appendingPathComponent(safe)
            try? "dummy".write(to: url, atomically: true, encoding: .utf8)
        }
        let ready = await store.isReady()
        XCTAssertTrue(ready)
    }

    func testPhrasebookDirectMatch() {
        XCTAssertEqual(OfflinePhrasebook.translate("hello world"), "xin chào thế giới")
        XCTAssertEqual(OfflinePhrasebook.translate("Hello World"), "xin chào thế giới")
        XCTAssertEqual(OfflinePhrasebook.translate("thank you"), "cảm ơn")
    }

    func testPhrasebookWordFallback() throws {
        // "hello friend" -> "xin chào bạn bè" via word fallback
        let result = OfflinePhrasebook.translate("hello friend")
        XCTAssertNotNil(result)
        XCTAssertTrue(try XCTUnwrap(result?.contains("xin chào")))
    }

    func testPhrasebookReturnsNilForUnknown() {
        XCTAssertNil(OfflinePhrasebook.translate("completely unknown phrase xyz"))
    }

    func testOfflineTranslatorThrowsWhenNotReady() async throws {
        let dir = temporaryDirectory()
        let store = try OfflineTranslationStore(
            defaults: XCTUnwrap(UserDefaults(suiteName: "test.offline.throw.\(UUID().uuidString)")),
            fileManager: .default,
            urlSession: .shared,
            storageDirectory: dir
        )
        let translator = OfflineTranslator(store: store)
        do {
            // Use sentence NOT in phrasebook so it requires Bergamot files
            _ = try await translator.translate(text: "This is a long sentence not in phrasebook xyz", from: .english, to: .vietnamese)
            XCTFail("Should throw notReady")
        } catch {
            // Expect OfflineTranslationError.notReady
            XCTAssertTrue(error is OfflineTranslationError)
        }
    }

    func testOfflineTranslatorThrowsForUnsupportedPair() async throws {
        let dir = temporaryDirectory()
        let store = try OfflineTranslationStore(
            defaults: XCTUnwrap(UserDefaults(suiteName: "test.offline.unsupported.\(UUID().uuidString)")),
            fileManager: .default,
            urlSession: .shared,
            storageDirectory: dir
        )
        // Create dummy files to make ready
        for key in OfflineDownloadPlan.requiredKeys {
            let safe = key.replacingOccurrences(of: ":", with: "_")
            let url = dir.appendingPathComponent(safe)
            try? "dummy".write(to: url, atomically: true, encoding: .utf8)
        }
        let translator = OfflineTranslator(store: store)
        do {
            _ = try await translator.translate(text: "hello", from: .vietnamese, to: .english)
            XCTFail("Should throw pairNotSupported")
        } catch let err as OfflineTranslationError {
            if case .pairNotSupported = err { } else {
                XCTFail("Wrong error")
            }
        } catch {
            XCTFail("Wrong error type")
        }
    }

    func testTranslationManagerOfflineFirst() async throws {
        let dir = temporaryDirectory()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "test.manager.offline.\(UUID().uuidString)"))
        // Enable offline in defaults? We'll init store separately
        let store = OfflineTranslationStore(defaults: defaults, fileManager: .default, urlSession: .shared, storageDirectory: dir)
        for key in OfflineDownloadPlan.requiredKeys {
            let safe = key.replacingOccurrences(of: ":", with: "_")
            let url = dir.appendingPathComponent(safe)
            try? "dummy".write(to: url, atomically: true, encoding: .utf8)
        }
        store.isEnabled = true
        // Wait for readyCache to be invalidated - create new manager with same store
        let manager = TranslationManager(offlineStore: store)
        manager.offlineTranslationEnabled = true
        // hello world should be translated via phrasebook offline (now returns phrasebook suffix)
        let result = try? await manager.translate(text: "hello world")
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.text, "xin chào thế giới")
        XCTAssertTrue(result?.engineName.contains("Offline (en→vi)") == true)
    }

    /// Helper
    private func temporaryDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("offline-test-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
