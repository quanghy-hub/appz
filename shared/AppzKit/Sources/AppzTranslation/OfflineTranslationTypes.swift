import Foundation

public enum OfflineTranslationError: LocalizedError, Equatable {
    case notAvailable
    case pairNotSupported

    public var errorDescription: String? {
        switch self {
        case .notAvailable:
            "Translation not available in offline phrasebook"
        case .pairNotSupported:
            "Pair not supported by offline phrasebook"
        }
    }

    /// Maps the phrasebook failure onto the shared typed error.
    public func engineError(engine: String, domain: String) -> TranslationEngineError {
        switch self {
        case .pairNotSupported:
            TranslationEngineError.makeUnsupportedLanguage(
                engine: engine,
                domain: domain,
                detail: "The offline phrasebook doesn't support this language pair.",
                code: 415
            )
        case .notAvailable:
            TranslationEngineError.makeUnsupportedLanguage(
                engine: engine,
                domain: domain,
                detail: "The offline phrasebook has no entry for this text.",
                code: 404
            )
        }
    }
}
