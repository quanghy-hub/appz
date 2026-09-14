import Foundation

public enum ClipboardHistoryPersistenceIssue: Equatable, Sendable {
    case storageDirectoryUnavailable(String)
    case manifestUnreadable(String)
    case manifestCorrupt(String)
    case manifestWriteFailed(String)
    case imageCleanupFailed(String)

    public var message: String {
        switch self {
        case let .storageDirectoryUnavailable(detail):
            "Clipboard history storage is unavailable: \(detail)"
        case let .manifestUnreadable(detail):
            "Clipboard history manifest could not be read: \(detail)"
        case let .manifestCorrupt(detail):
            "Clipboard history manifest was corrupt and has been backed up: \(detail)"
        case let .manifestWriteFailed(detail):
            "Clipboard history manifest could not be saved: \(detail)"
        case let .imageCleanupFailed(detail):
            "Clipboard history image cleanup failed: \(detail)"
        }
    }
}
