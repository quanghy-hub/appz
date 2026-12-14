import Foundation

/// Explicit policy describing when the manager may move on to another configured engine.
///
/// Every failure except cancellation is fallback-eligible *when another candidate engine
/// supports the language pair*: unsupported-language and configuration failures are
/// engine-specific (one engine's missing pair/credentials must not mask a capable engine),
/// so they are terminal only when no candidates remain.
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
    /// Only cancellation is never fall-backable. The manager additionally requires a
    /// remaining candidate that supports the pair before actually falling back, so in
    /// practice unsupported-language/configuration failures surface as-is at chain end.
    public func allowsFallback(after error: TranslationEngineError) -> Bool {
        guard isEnabled else { return false }
        switch error.kind {
        case .cancelled: return false
        case .network, .rateLimited, .authentication, .invalidResponse,
             .unsupportedLanguage, .configuration, .textTooLong: return true
        }
    }
}
