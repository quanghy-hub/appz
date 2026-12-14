import AppzTranslation
import Foundation

public extension TranslationEngineError {
    /// Builds a representative error for a kind so policies can be tested exhaustively.
    static func make(kind: TranslationErrorKind) -> TranslationEngineError {
        let details = TranslationFailureDetails(
            engine: "Test Engine",
            domain: "TestEngine",
            code: 0
        )
        switch kind {
        case .network: return .network(details)
        case .authentication: return .authentication(details)
        case .unsupportedLanguage: return .unsupportedLanguage(details)
        case .rateLimited: return .rateLimited(details)
        case .cancelled: return .cancelled(details)
        case .invalidResponse: return .invalidResponse(details)
        case .configuration: return .configuration(details)
        case .textTooLong: return .textTooLong(details)
        }
    }
}
