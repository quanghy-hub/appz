import Foundation

/// Single source for the result-list and cache size limits used across Seek.
public enum SearchLimits {
    /// Maximum app-mode results shown.
    public static let appResultsLimit = 50
    /// Maximum folder-mode results shown.
    public static let folderResultsLimit = 100
    /// Maximum cached Finder icons.
    public static let iconCacheLimit = 200
    /// Maximum running apps pulled for the empty-query browsing list.
    public static let runningAppsLimit = 30
    /// Default result cap for the pure matchers.
    public static let defaultRankLimit = 8
    /// Default cap for `RunningApps.current`.
    public static let defaultRunningLimit = 8
}
