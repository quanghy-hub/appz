import Foundation

@MainActor
public final class OfflineTranslator: TranslationEngine {
    public let name = "Offline phrasebook"
    public let identifier: TranslationEngineIdentifier = .offline
    public let failureDomain = "OfflineTranslator"

    public init() {}

    public func supports(from: Language, to: Language) -> Bool {
        OfflinePhrasebook.isPairSupported(source: from, target: to)
    }

    public func translate(text: String, from: Language, to: Language) async throws -> TranslationResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return TranslationResult(text: "", sourceText: text, sourceLanguage: from, targetLanguage: to, engineName: name)
        }
        guard OfflinePhrasebook.isPairSupported(source: from, target: to) else {
            throw OfflineTranslationError.pairNotSupported
        }
        guard let translated = OfflinePhrasebook.translate(text, from: from, to: to) else {
            throw OfflineTranslationError.notAvailable
        }
        return TranslationResult(text: translated, sourceText: text, sourceLanguage: from, targetLanguage: to, engineName: name)
    }

    public func tryTranslateResult(text: String, from: Language, to: Language) -> TranslationResult? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              OfflinePhrasebook.isPairSupported(source: from, target: to),
              let translated = OfflinePhrasebook.translate(text, from: from, to: to)
        else {
            return nil
        }
        return TranslationResult(text: translated, sourceText: text, sourceLanguage: from, targetLanguage: to, engineName: name)
    }
}

public typealias OfflinePhrasebookTranslator = OfflineTranslator
