import AppzKitTestSupport
import AppzTranslation
import XCTest

final class TranslationResultTests: XCTestCase {
    func testDefaultFallbackNoticeIsNil() {
        let result = TranslationResult(
            text: "Hello",
            sourceText: "Xin chào",
            sourceLanguage: .vietnamese,
            targetLanguage: .english,
            engineName: "Mock"
        )
        XCTAssertNil(result.fallbackNotice)
    }

    func testFallbackNoticeRoundTrips() {
        let notice = "Offline fallback engine used"
        var result = TranslationResult(
            text: "Hello",
            sourceText: "Xin chào",
            sourceLanguage: .vietnamese,
            targetLanguage: .english,
            engineName: "Mock",
            fallbackNotice: notice
        )
        XCTAssertEqual(result.fallbackNotice, notice)

        result.fallbackNotice = "Updated notice"
        XCTAssertEqual(result.fallbackNotice, "Updated notice")

        result.fallbackNotice = nil
        XCTAssertNil(result.fallbackNotice)
    }

    @MainActor
    func testExistingMemberwiseStyleConstructionCompiles() async throws {
        // MockTranslationEngine uses the 5-arg memberwise-style construction without fallbackNotice.
        let mockEngine = MockTranslationEngine(
            name: "Mock",
            stubResult: TranslationResult(
                text: "mock translated",
                sourceText: "hello",
                sourceLanguage: .english,
                targetLanguage: .vietnamese,
                engineName: "Mock"
            )
        )
        let translated = try await mockEngine.translate(text: "hello", from: .english, to: .vietnamese)
        XCTAssertEqual(translated.text, "mock translated")
        XCTAssertNil(translated.fallbackNotice)
    }
}
