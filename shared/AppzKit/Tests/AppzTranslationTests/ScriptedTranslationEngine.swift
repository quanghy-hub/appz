import AppzTranslation
import Foundation

/// Test double that records calls and can fail with scripted typed errors.
@MainActor
final class ScriptedTranslationEngine: TranslationEngine {
    let name: String
    let identifier: TranslationEngineIdentifier
    var failureDomain: String {
        name
    }

    var isOffline: Bool {
        identifier == .offline
    }

    /// Errors thrown by the next attempts, in order; once consumed the engine succeeds.
    var scriptedErrors: [TranslationEngineError] = []
    /// Error that keeps failing on every attempt.
    var persistentError: TranslationEngineError?
    var translatedText = "ok"
    var supportsAllPairs = true

    private(set) var translateCallCount = 0
    private(set) var receivedPairs: [(from: Language, to: Language)] = []

    init(name: String, identifier: TranslationEngineIdentifier = .custom) {
        self.name = name
        self.identifier = identifier
    }

    func supports(from: Language, to: Language) -> Bool {
        supportsAllPairs && from != to
    }

    func translate(text: String, from: Language, to: Language) async throws -> TranslationResult {
        translateCallCount += 1
        receivedPairs.append((from, to))
        if let persistentError {
            throw persistentError
        }
        if !scriptedErrors.isEmpty {
            throw scriptedErrors.removeFirst()
        }
        return TranslationResult(
            text: translatedText,
            sourceText: text,
            sourceLanguage: from,
            targetLanguage: to,
            engineName: name
        )
    }
}
