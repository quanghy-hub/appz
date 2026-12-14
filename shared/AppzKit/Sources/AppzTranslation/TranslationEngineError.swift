import Foundation

/// Category of a translation failure.
///
/// Callers use this to tell a transient engine problem (`network`, `rateLimited`) apart
/// from a setup problem (`authentication`, `configuration`) and from a user/content
/// problem (`unsupportedLanguage`). `cancelled` must never be retried or surfaced as a failure.
public enum TranslationErrorKind: String, CaseIterable, Codable, Sendable {
    case network
    case authentication
    case unsupportedLanguage
    case rateLimited
    case cancelled
    case invalidResponse
    case configuration
    /// The text was too long for a single provider request (HTTP 414). Not retryable as-is:
    /// retrying the unchanged text will fail again, but another engine may accept it.
    case textTooLong

    /// `true` when a caller can distinguish a configuration/setup problem from an engine problem.
    public var isConfigurationProblem: Bool {
        switch self {
        case .configuration: true
        case .network, .authentication, .unsupportedLanguage, .rateLimited, .cancelled, .invalidResponse, .textTooLong: false
        }
    }
}

/// Raw details of a provider failure.
///
/// The typed error keeps the provider identity (`engine`/`domain`) and status (`code`) so
/// logging and tests can still inspect exactly what the provider reported.
public struct TranslationFailureDetails: Equatable, Sendable {
    /// Display name of the engine, e.g. `"Google Translate"`.
    public let engine: String
    /// Stable provider identity, e.g. `"GoogleTranslator"`.
    public let domain: String
    /// Provider status code (HTTP status when there was one).
    public let code: Int
    public let httpStatus: Int?
    public let urlErrorCode: URLError.Code?
    /// Server-supplied `Retry-After` delay (HTTP 429), when present.
    public let retryAfter: Duration?
    /// Human readable reason. Kept verbatim when the provider supplied one.
    public let detail: String?

    public init(
        engine: String,
        domain: String,
        code: Int,
        httpStatus: Int? = nil,
        urlErrorCode: URLError.Code? = nil,
        retryAfter: Duration? = nil,
        detail: String? = nil
    ) {
        self.engine = engine
        self.domain = domain
        self.code = code
        self.httpStatus = httpStatus
        self.urlErrorCode = urlErrorCode
        self.retryAfter = retryAfter
        self.detail = detail
    }
}

/// Typed translation failure. Every provider maps its failures onto this enum so the
/// manager can decide on retry and fallback without string matching.
public enum TranslationEngineError: Error, Equatable, Sendable {
    case network(TranslationFailureDetails)
    case authentication(TranslationFailureDetails)
    case unsupportedLanguage(TranslationFailureDetails)
    case rateLimited(TranslationFailureDetails)
    case cancelled(TranslationFailureDetails)
    case invalidResponse(TranslationFailureDetails)
    case configuration(TranslationFailureDetails)
    case textTooLong(TranslationFailureDetails)

    public var kind: TranslationErrorKind {
        switch self {
        case .network: .network
        case .authentication: .authentication
        case .unsupportedLanguage: .unsupportedLanguage
        case .rateLimited: .rateLimited
        case .cancelled: .cancelled
        case .invalidResponse: .invalidResponse
        case .configuration: .configuration
        case .textTooLong: .textTooLong
        }
    }

    public var details: TranslationFailureDetails {
        switch self {
        case let .network(details),
             let .authentication(details),
             let .unsupportedLanguage(details),
             let .rateLimited(details),
             let .cancelled(details),
             let .invalidResponse(details),
             let .configuration(details),
             let .textTooLong(details):
            details
        }
    }

    public var engine: String {
        details.engine
    }

    /// Transient failures worth a bounded retry. Cancellation is never retryable.
    public var isRetryable: Bool {
        switch kind {
        case .network, .rateLimited: true
        case .authentication, .unsupportedLanguage, .cancelled, .invalidResponse, .configuration, .textTooLong: false
        }
    }

    /// `true` for setup problems (missing engine/credentials) rather than provider failures.
    public var isConfigurationProblem: Bool {
        kind.isConfigurationProblem
    }

    /// Reason of the failure without guidance, e.g. `"Google Translate is rate limiting requests (HTTP 429)."`.
    public var message: String {
        if let detail = details.detail, !detail.isEmpty {
            return detail
        }
        let engine = details.engine.isEmpty ? "The translation engine" : details.engine
        switch kind {
        case .network:
            return "Couldn't reach \(engine)."
        case .authentication:
            return "\(engine) rejected the credentials or the request (HTTP \(details.code))."
        case .unsupportedLanguage:
            return "\(engine) doesn't support this language pair."
        case .rateLimited:
            return "\(engine) is rate limiting requests."
        case .cancelled:
            return "The translation was cancelled."
        case .invalidResponse:
            return "\(engine) returned an unexpected response."
        case .configuration:
            return "\(engine) isn't available."
        case .textTooLong:
            return "\(engine) couldn't translate the text because it is too long for a single request."
        }
    }

    /// Actionable next step shown in the UI.
    public var recoverySuggestion: String? {
        switch kind {
        case .network:
            "Check your internet connection, then retry."
        case .authentication:
            "Check the API credentials in Settings → Translation, then retry."
        case .unsupportedLanguage:
            "Turn off auto-detect and pick the languages manually, or translate a longer passage."
        case .rateLimited:
            "Wait a few seconds and retry, or pick another engine in Settings → Translation."
        case .cancelled:
            nil
        case .invalidResponse:
            "Retry, or pick another engine in Settings → Translation."
        case .configuration:
            "Pick an available engine in Settings → Translation."
        case .textTooLong:
            "Shorten the text or split it into smaller passages, then retry."
        }
    }

    /// Message for the UI: the reason plus the actionable next step.
    public var userFacingMessage: String {
        guard let suggestion = recoverySuggestion, !message.localizedCaseInsensitiveContains(suggestion) else { return message }
        return "\(message) \(suggestion)"
    }

    /// Copy of this failure whose `detail` (and therefore `localizedDescription`) already
    /// contains the actionable next step. Used at the manager boundary so any UI that only
    /// renders `localizedDescription` still shows something the user can act on.
    public func enrichedForDisplay() -> TranslationEngineError {
        let enriched = TranslationFailureDetails(
            engine: details.engine,
            domain: details.domain,
            code: details.code,
            httpStatus: details.httpStatus,
            urlErrorCode: details.urlErrorCode,
            retryAfter: details.retryAfter,
            detail: userFacingMessage
        )
        return Self.make(kind: kind, details: enriched)
    }
}

// MARK: - LocalizedError

extension TranslationEngineError: LocalizedError {
    /// Provider supplied messages are kept verbatim so callers/tests see exactly what the
    /// provider reported; use `userFacingMessage` for the actionable UI copy.
    public var errorDescription: String? {
        if let detail = details.detail, !detail.isEmpty {
            return detail
        }
        return userFacingMessage
    }

}

extension TranslationEngineError: CustomNSError {
    public static let errorDomain = "TranslationEngine"

    public var errorCode: Int {
        details.code
    }

    public var errorUserInfo: [String: Any] {
        var info: [String: Any] = [
            NSLocalizedDescriptionKey: message,
            Self.engineKey: details.engine,
            Self.kindKey: kind.rawValue,
            Self.providerDomainKey: details.domain,
            Self.codeKey: details.code
        ]
        if let suggestion = recoverySuggestion {
            info[NSLocalizedRecoverySuggestionErrorKey] = suggestion
        }
        return info
    }

    public static let engineKey = "TranslationEngineName"
    public static let kindKey = "TranslationErrorKind"
    public static let providerDomainKey = "TranslationProviderDomain"
    public static let codeKey = "TranslationProviderCode"
}

// MARK: - Factories and normalisation

public extension TranslationEngineError {
    /// Single construction point for every typed failure; the named factories below delegate here.
    static func make(kind: TranslationErrorKind, details: TranslationFailureDetails) -> TranslationEngineError {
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

    static func make(
        kind: TranslationErrorKind,
        engine: String,
        domain: String,
        code: Int,
        httpStatus: Int? = nil,
        urlErrorCode: URLError.Code? = nil,
        detail: String? = nil
    ) -> TranslationEngineError {
        make(kind: kind, details: TranslationFailureDetails(
            engine: engine, domain: domain, code: code,
            httpStatus: httpStatus, urlErrorCode: urlErrorCode, detail: detail
        ))
    }

    /// Keyless engines (Google / MyMemory) have no credentials to reject, so their 401/403
    /// responses are quota/forbidden problems, not authentication failures. Credentialed
    /// engines (Youdao official API) keep the authentication mapping for 401/403.
    private static func isKeylessEngine(engine: String, domain: String) -> Bool {
        let haystack = "\(engine) \(domain)".lowercased()
        return haystack.contains("google") || haystack.contains("mymemory")
    }

    /// Maps an HTTP status onto a typed failure.
    ///
    /// - Parameter requiresCredentials: `nil` infers from the engine (Google/MyMemory are
    ///   keyless); pass explicitly for credentialed engines.
    static func makeHTTPFailure(
        status: Int,
        engine: String,
        domain: String,
        requiresCredentials: Bool? = nil,
        retryAfter: Duration? = nil,
        detail: String? = nil
    ) -> TranslationEngineError {
        let keyless = !(requiresCredentials ?? !isKeylessEngine(engine: engine, domain: domain))
        let details = TranslationFailureDetails(
            engine: engine,
            domain: domain,
            code: status,
            httpStatus: status,
            retryAfter: retryAfter,
            detail: detail ?? defaultHTTPDetail(status: status, engine: engine, keyless: keyless)
        )
        let kind: TranslationErrorKind = switch status {
        case 401: .authentication
        case 403:
            // Keyless engines: quota/forbidden, retryable rate limit — not a credential problem.
            keyless ? .rateLimited : .authentication
        case 408: .network // request timeout: transient, retryable
        case 414: .textTooLong // URI too long: unchanged retry will fail again
        case 429: .rateLimited
        case 500 ... 599: .network
        default: .invalidResponse
        }
        return make(kind: kind, details: details)
    }

    private static func defaultHTTPDetail(status: Int, engine: String, keyless: Bool = false) -> String {
        switch status {
        case 401, 403:
            keyless
                ? "\(engine) rejected the request (HTTP \(status)); the free quota may be exhausted."
                : "\(engine) rejected the request (HTTP \(status))."
        case 408:
            "\(engine) timed out handling the request (HTTP \(status))."
        case 414:
            "\(engine) couldn't translate this text because it is too long for a single request (HTTP \(status))."
        case 429:
            "\(engine) is rate limiting requests (HTTP \(status))."
        case 500 ... 599:
            "\(engine) is temporarily unavailable (HTTP \(status))."
        default:
            "\(engine) could not translate this text (HTTP \(status))."
        }
    }

    /// Maps a malformed / unusable provider payload.
    static func makeInvalidResponse(
        engine: String,
        domain: String,
        detail: String = "The translation response could not be read.",
        code: Int = 500
    ) -> TranslationEngineError {
        make(kind: .invalidResponse, engine: engine, domain: domain, code: code, detail: detail)
    }

    static func makeRateLimited(
        engine: String,
        domain: String,
        detail: String,
        code: Int = 429
    ) -> TranslationEngineError {
        make(kind: .rateLimited, engine: engine, domain: domain, code: code, detail: detail)
    }

    static func makeAuthenticationFailure(
        engine: String,
        domain: String,
        detail: String,
        code: Int = 401
    ) -> TranslationEngineError {
        make(kind: .authentication, engine: engine, domain: domain, code: code, detail: detail)
    }

    static func makeUnsupportedLanguage(
        engine: String,
        domain: String,
        detail: String,
        code: Int = 415
    ) -> TranslationEngineError {
        make(kind: .unsupportedLanguage, engine: engine, domain: domain, code: code, detail: detail)
    }

    static func makeCancelled(engine: String = "", domain: String = "TranslationEngine") -> TranslationEngineError {
        make(kind: .cancelled, engine: engine, domain: domain, code: -999, detail: "The translation was cancelled.")
    }

    static func makeTextTooLong(
        engine: String,
        domain: String,
        detail: String = "The text is too long to translate in a single request.",
        code: Int = 414
    ) -> TranslationEngineError {
        make(kind: .textTooLong, engine: engine, domain: domain, code: code, detail: detail)
    }

    static func makeConfiguration(
        engine: String,
        domain: String,
        detail: String,
        code: Int = 404
    ) -> TranslationEngineError {
        make(kind: .configuration, engine: engine, domain: domain, code: code, detail: detail)
    }

    /// Maps a transport-level error (`URLError`, `CancellationError`, …) onto a typed failure.
    static func makeTransportFailure(
        _ error: Error,
        engine: String,
        domain: String
    ) -> TranslationEngineError {
        if let typed = error as? TranslationEngineError {
            return typed
        }
        if error is CancellationError {
            return make(kind: .cancelled, engine: engine, domain: domain, code: NSURLErrorCancelled)
        }
        if let urlError = error as? URLError {
            if urlError.code == .cancelled {
                return make(kind: .cancelled, engine: engine, domain: domain, code: NSURLErrorCancelled, urlErrorCode: .cancelled)
            }
            return make(
                kind: .network, engine: engine, domain: domain,
                code: urlError.errorCode, urlErrorCode: urlError.code,
                detail: "Couldn't reach \(engine) (\(urlError.localizedDescription))."
            )
        }
        return make(
            kind: .network, engine: engine, domain: domain,
            code: (error as NSError).code,
            detail: "Couldn't reach \(engine) (\(error.localizedDescription))."
        )
    }

    /// Passes typed errors through, otherwise maps a foreign error onto this enum.
    static func normalized(
        _ error: Error,
        engine: String,
        domain: String
    ) -> TranslationEngineError {
        if let typed = error as? TranslationEngineError {
            return typed
        }
        if let offline = error as? OfflineTranslationError {
            return offline.engineError(engine: engine, domain: domain)
        }
        if error is CancellationError || error is URLError {
            return makeTransportFailure(error, engine: engine, domain: domain)
        }
        return make(
            kind: .invalidResponse, engine: engine, domain: domain,
            code: (error as NSError).code,
            detail: "\(engine) returned an unexpected response (\(error.localizedDescription))."
        )
    }
}
