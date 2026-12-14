import Foundation

/// Named timing constants for scanning, in one place.
enum SearchTuning {
    /// Minimum interval between two index refreshes unless forced.
    static let minRefreshInterval: TimeInterval = 10
    /// Pause in typing before the first folder scan of a session starts.
    static let folderScanDebounce: Duration = .milliseconds(120)
}
