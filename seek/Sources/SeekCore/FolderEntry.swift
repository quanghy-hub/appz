import Foundation

public struct FolderEntry: Identifiable, Hashable, Sendable {
    public let name: String
    public let url: URL
    public let isDirectory: Bool
    public let normalizedName: String
    public let nameInitials: String
    public let normalizedPath: String

    public init(name: String, url: URL, isDirectory: Bool = true) {
        self.name = name
        self.url = url
        self.isDirectory = isDirectory
        let normName = AppMatcher.normalize(name)
        normalizedName = normName
        let words = normName.split { $0 == " " || $0 == "-" || $0 == "_" || $0 == "." }
        nameInitials = String(words.compactMap(\.first))
        normalizedPath = AppMatcher.normalize(url.path)
    }

    public var id: String {
        url.path
    }

    /// Returns the folder's full path with the home directory abbreviated to "~".
    public func displayPath(home: String) -> String {
        // Same abbreviation the app-side `abbreviatedParentPath` applies; inlined because
        // SeekCore must not depend on the app target's UI helpers.
        if url.path == home {
            return "~"
        }
        if url.path.hasPrefix(home + "/") {
            return "~" + String(url.path.dropFirst(home.count))
        }
        return url.path
    }
}
