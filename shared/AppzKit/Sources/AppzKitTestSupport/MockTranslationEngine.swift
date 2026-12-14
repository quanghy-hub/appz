import AppzTranslation
import Foundation

/// Shared test double for `TranslationEngine` (formerly duplicated in AppzKit and TextZ tests).
@MainActor
public final class MockTranslationEngine: TranslationEngine {
    public let name: String
    public var stubResult: TranslationResult
    public var shouldThrow: Error?
    public private(set) var translateCallCount = 0
    public private(set) var lastText: String?

    public init(name: String = "Mock", stubResult: TranslationResult? = nil) {
        self.name = name
        self.stubResult = stubResult ?? TranslationResult(
            text: "mock translated",
            sourceText: "hello",
            sourceLanguage: .english,
            targetLanguage: .vietnamese,
            engineName: name
        )
    }

    public func translate(text: String, from: Language, to: Language) async throws -> TranslationResult {
        translateCallCount += 1
        lastText = text
        if let error = shouldThrow {
            throw error
        }
        return TranslationResult(text: stubResult.text, sourceText: text, sourceLanguage: from, targetLanguage: to, engineName: name)
    }
}
