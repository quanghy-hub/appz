@testable import TranslatZ
import XCTest

final class TranslationIntegrationTests: XCTestCase {
    @MainActor
    func testTranslationEngines() async throws {
        // Skip live tests in CI/offline — use mock instead. Set env LIVE_TRANSLATION=1 to re-enable.
        if ProcessInfo.processInfo.environment["LIVE_TRANSLATION"] == nil {
            throw XCTSkip("Skipping live translation integration — set LIVE_TRANSLATION=1 to enable")
        }
        print("=== START TRANSLATION TESTS ===")

        let manager = TranslationManager()

        // 1. Test Google + auto detect English -> Vietnamese
        manager.activeEngineName = "Google Translate"
        manager.autoDetectLanguage = true
        do {
            let res = try await manager.translate(text: "Hello world")
            print("Google (Auto EN->VI): 'Hello world' -> '\(res.text)' (Detected: \(res.sourceLanguage.rawValue) -> \(res.targetLanguage.rawValue))")
            XCTAssertFalse(res.text.isEmpty)
        } catch let err as NSError where err.code == 429 {
            throw XCTSkip("Rate limited 429 — skipping")
        } catch {
            XCTFail("Google EN->VI error: \(error)")
        }

        // 2. Test Google + auto detect Vietnamese -> English
        do {
            let res = try await manager.translate(text: "Xin chào thế giới")
            print("Google (Auto VI->EN): 'Xin chào thế giới' -> '\(res.text)' (Detected: \(res.sourceLanguage.rawValue) -> \(res.targetLanguage.rawValue))")
            XCTAssertFalse(res.text.isEmpty)
        } catch let err as NSError where err.code == 429 {
            throw XCTSkip("Rate limited 429 — skipping")
        } catch {
            XCTFail("Google VI->EN error: \(error)")
        }

        // 3. Test Youdao fallback (English -> Vietnamese in free mode)
        manager.activeEngineName = "Youdao Translate"
        do {
            let res = try await manager.translate(text: "Hello")
            print("Youdao Fallback (EN->VI): 'Hello' -> '\(res.text)' (Returned engine: \(res.engineName))")
            XCTAssertFalse(res.text.isEmpty)
        } catch let err as NSError where err.code == 429 {
            throw XCTSkip("Rate limited 429 — skipping")
        } catch {
            XCTFail("Youdao fallback error: \(error)")
        }

        // 4. Test free MyMemory without a key
        manager.activeEngineName = "MyMemory Translate"
        do {
            let res = try await manager.translate(text: "Hello")
            print("MyMemory (Auto EN->VI): 'Hello' -> '\(res.text)' (Detected: \(res.sourceLanguage.rawValue) -> \(res.targetLanguage.rawValue))")
            XCTAssertFalse(res.text.isEmpty)
        } catch let err as NSError where err.code == 429 {
            throw XCTSkip("Rate limited 429 — skipping")
        } catch {
            XCTFail("MyMemory EN->VI error: \(error)")
        }

        print("=== TESTS COMPLETE ===")
    }
}
