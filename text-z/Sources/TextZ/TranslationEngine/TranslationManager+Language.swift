import AppzTranslation
import Foundation

public extension TranslationManager {
    internal static func splitLongUnit(_ unit: String, maxLength: Int) -> [String] {
        guard maxLength > 0 else { return unit.isEmpty ? [] : [unit] }
        var pieces: [String] = []
        var remainder = unit[...]
        while remainder.utf8.count > maxLength {
            var bytes = 0
            var limitIndex = remainder.startIndex
            while limitIndex < remainder.endIndex {
                let nextIndex = remainder.index(after: limitIndex)
                let charBytes = remainder[limitIndex ..< nextIndex].utf8.count
                if bytes + charBytes > maxLength, limitIndex > remainder.startIndex {
                    break
                }
                bytes += charBytes
                limitIndex = nextIndex
            }
            let prefix = remainder[..<limitIndex]
            if let boundary = prefix.lastIndex(where: { $0.isWhitespace }), boundary > remainder.startIndex {
                let cut = remainder.index(after: boundary)
                pieces.append(String(remainder[..<cut]))
                remainder = remainder[cut...]
            } else {
                pieces.append(String(prefix))
                remainder = remainder[limitIndex...]
            }
        }
        if !remainder.isEmpty { pieces.append(String(remainder)) }
        return pieces
    }

    internal static func joinTranslatedChunks(_ translated: [String], sourceChunks: [String]) -> String {
        var joined = ""
        for (index, chunk) in translated.enumerated() {
            let core = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !core.isEmpty else { continue }
            joined += core
            guard index < sourceChunks.count - 1 else { break }
            let source = sourceChunks[index]
            let trailingWhitespace = String(source.reversed().prefix { $0.isWhitespace }.reversed())
            joined += trailingWhitespace.isEmpty ? " " : trailingWhitespace
        }
        return joined
    }

    /// Resolves the language pair for `text`.
    ///
    /// Auto-detect uses the detected source language and never silently coerces an unknown
    /// language into English → Vietnamese; unsupported or undetectable text throws
    /// `TranslationEngineError.unsupportedLanguage`.
    func resolveTranslationLanguages(for text: String) throws -> (from: Language, to: Language) {
        guard autoDetectLanguage else {
            return (sourceLanguage, targetLanguage)
        }

        guard let detected = languageDetector.detectLanguage(of: text) else {
            let detectedCode = languageDetector.detectLanguageCode(of: text)
            let detail = if let detectedCode {
                L10n.format("error.languageUnsupported %@", detectedCode)
            } else {
                L10n.string("error.languageUndetected")
            }
            throw TranslationEngineError.makeUnsupportedLanguage(
                engine: activeEngineName,
                domain: Self.failureDomain,
                detail: detail,
                code: 415
            )
        }

        return (detected, resolvedTarget(for: detected))
    }

    /// Non-throwing convenience used by the UI. Falls back to the configured pair when the
    /// language can't be detected; `translate(text:)` throws instead of translating blindly.
    func detectLanguage(of text: String) -> (from: Language, to: Language) {
        (try? resolveTranslationLanguages(for: text)) ?? (sourceLanguage, targetLanguage)
    }

    /// Deterministic auto-detect target: the configured target, unless that equals the
    /// detected source — then English, unless the detected language is English, then
    /// Vietnamese. This single helper backs both `resolveTranslationLanguages` (engine
    /// path) and `detectLanguage` (UI path), so both always agree on the pair.
    private func resolvedTarget(for detected: Language) -> Language {
        guard detected == targetLanguage else { return targetLanguage }
        return detected == .english ? .vietnamese : .english
    }

    func swapLanguages() {
        let oldSource = sourceLanguage
        sourceLanguage = targetLanguage
        targetLanguage = oldSource
        autoDetectLanguage = false
    }
}

extension TranslationResult {
    /// Annotates the result when a fallback engine answered instead of the active one.
    func withFallbackContext(failedEngine: String?, reason: String?, usedEngine: String?) -> TranslationResult {
        guard let failedEngine, let usedEngine else {
            return self
        }
        var result = self
        let detail = reason.map { " (\($0))" } ?? ""
        result.fallbackNotice = L10n.format(
            "engine.fallbackNotice %@ %@ %@",
            failedEngine,
            detail,
            usedEngine
        )
        return result
    }
}
