import Foundation
@testable import TranslatZ

@MainActor
final class MockTranslationEngine: TranslationEngine {
    let name: String
    var stubResult: TranslationResult
    var shouldThrow: Error?
    var translateCallCount = 0
    var lastText: String?

    init(name: String = "Mock", stubResult: TranslationResult? = nil) {
        self.name = name
        self.stubResult = stubResult ?? TranslationResult(
            text: "mock translated",
            sourceText: "hello",
            sourceLanguage: .english,
            targetLanguage: .vietnamese,
            engineName: name
        )
    }

    func translate(text: String, from: Language, to: Language) async throws -> TranslationResult {
        translateCallCount += 1
        lastText = text
        if let error = shouldThrow {
            throw error
        }
        return TranslationResult(text: stubResult.text, sourceText: text, sourceLanguage: from, targetLanguage: to, engineName: name)
    }
}
