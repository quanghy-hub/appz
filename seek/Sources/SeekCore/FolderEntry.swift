import Foundation

public struct FolderEntry: Identifiable, Hashable, Sendable {
    public let name: String
    public let url: URL
    public let isDirectory: Bool
    public let normalizedName: String
    public let nameInitials: String
    /// Normalized full path (stored once at init; used for path matching).
    public let normalizedPath: String
    /// Word initials of `normalizedPath`, precomputed once for path-mode queries.
    public let normalizedPathInitials: String

    public init(name: String, url: URL, isDirectory: Bool = true) {
        self.name = name
        self.url = url
        self.isDirectory = isDirectory
        let normName = AppMatcher.normalize(name)
        normalizedName = normName
        nameInitials = SearchScoring.initials(of: normName)
        let normPath = AppMatcher.normalize(url.path)
        normalizedPath = normPath
        normalizedPathInitials = SearchScoring.initials(of: normPath)
    }

    public var id: String {
        url.path
    }
}
