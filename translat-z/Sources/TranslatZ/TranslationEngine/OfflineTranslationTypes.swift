import Foundation

// MARK: - Offline Types (mirrors chromez gesture shared/offline-store + offline-translation)

public enum OfflineTranslationState: String, Codable, Sendable {
    case idle
    case downloading
    case ready
    case error
}

public struct OfflinePair: Sendable {
    public let key = "en-vi"
    public let sourceLanguage: Language = .english
    public let targetLanguage: Language = .vietnamese
    public let exportDir = "/models/en-vi/test_prompsit_Ep8JhBQ3QRizDT91JVy8KQ/exported"
    public let filePrefix = "envi"
    /// SHA256 of the uncompressed model file (from gesture background/offline-translation.js)
    public let modelSha256 = "04fa6044593a404c2aa02b3096f203880852df6f8f41e5eb966ed9f2b4366737"
}

public struct OfflineStatus: Sendable, Equatable {
    public var state: OfflineTranslationState
    public var step: Int
    public var totalSteps: Int
    public var label: String
    public var error: String
    public var installed: Bool
    public var host: String

    public static let initial = OfflineStatus(
        state: .idle,
        step: 0,
        totalSteps: 0,
        label: "",
        error: "",
        installed: false,
        host: "apple"
    )
}

public enum OfflineTranslationError: LocalizedError {
    case notReady
    case pairNotSupported
    case timeout
    case downloadFailed(String)
    case checksumMismatch(String)

    public var errorDescription: String? {
        switch self {
        case .notReady: return String(localized: "offline.notReady")
        case .pairNotSupported: return String(localized: "offline.pairNotSupported")
        case .timeout: return String(localized: "offline.timeout")
        case let .downloadFailed(msg): return msg
        case let .checksumMismatch(label): return String(localized: "offline.checksumMismatch \(label)")
        }
    }
}
