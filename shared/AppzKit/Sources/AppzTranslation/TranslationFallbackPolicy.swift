import Foundation

/// Explicit policy describing when the manager may move on to another configured engine.
///
/// Cancellation, configuration and unsupported-language failures are terminal: they are
/// reported to the user instead of being masked by a different engine.
public struct TranslationFallbackPolicy: Equatable, Sendable {
    public var isEnabled: Bool
    /// Let the offline phrasebook be used when the online engines fail.
    public var allowsOfflineFallback: Bool

    public init(isEnabled: Bool = true, allowsOfflineFallback: Bool = true) {
        self.isEnabled = isEnabled
        self.allowsOfflineFallback = allowsOfflineFallback
    }

    public static let `default` = TranslationFallbackPolicy()

    /// Fallback without the offline phrasebook (used when offline translation is disabled).
    public static let onlineOnly = TranslationFallbackPolicy(isEnabled: true, allowsOfflineFallback: false)

    /// Fallback disabled: report the active engine's failure as-is.
    public static let disabled = TranslationFallbackPolicy(isEnabled: false, allowsOfflineFallback: false)

    /// Whether another engine should be tried after `error`.
    ///
    /// Transient failures (network, rate limit), credential failures and malformed provider
    /// payloads are engine-specific, so another engine can succeed. Cancellation,
    /// configuration and unsupported-language failures are not.
    public func allowsFallback(after error: TranslationEngineError) -> Bool {
        guard isEnabled else { return false }
        switch error.kind {
        case .network, .rateLimited, .authentication, .invalidResponse: return true
        case .cancelled, .unsupportedLanguage, .configuration: return false
        }
    }
}
