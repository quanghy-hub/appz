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
}
