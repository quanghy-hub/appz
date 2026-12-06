import Foundation

public enum ConfigStoreError: Error, LocalizedError {
    case decodeFailed(Error, backupURL: URL?)
    case writeFailed(path: String, reason: String)
    case backupUnavailable(path: String)

    public var errorDescription: String? {
        switch self {
        case let .decodeFailed(error, backupURL):
            let backupMessage = backupURL.map { " Backup saved at \($0.path)." } ?? ""
            return "Could not decode TapMouse config: \(error.localizedDescription).\(backupMessage)"
        case let .writeFailed(path, reason):
            return "Could not write TapMouse config at \(path): \(reason)."
        case let .backupUnavailable(path):
            return "TapMouse config backup is unavailable at \(path)."
        }
    }
}
