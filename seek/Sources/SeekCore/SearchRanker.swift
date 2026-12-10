import Foundation

/// Pure (non-isolated, `Sendable`) result computation for folder mode.
///
/// Ranking up to 100k entries used to run on the main thread on every keystroke; the view
/// model now snapshots its inputs and hands them to this type from a background task.
public enum SearchRanker {
    /// Filesystem probe so tests can run without touching the disk.
    public struct FileSystemProbe: Sendable {
        /// `nil` when the path does not exist, otherwise whether it is a directory.
        public var kind: @Sendable (String) -> Bool?

        public init(kind: @escaping @Sendable (String) -> Bool?) {
            self.kind = kind
        }

        public static let live = FileSystemProbe { path in
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
                return nil
            }
            return isDirectory.boolValue
        }
    }

    /// Immutable inputs of one folder-mode result computation.
    public struct FolderQuery: Sendable {
        /// Query without the leading "/" that switches folder mode on.
        public var needle: String
        public var entries: [FolderEntry]
        public var usage: [String: Int]
        public var home: String
        public var recentPaths: [String]
        public var limit: Int

        public init(needle: String, entries: [FolderEntry], usage: [String: Int], home: String, recentPaths: [String], limit: Int) {
            self.needle = needle
            self.entries = entries
            self.usage = usage
            self.home = home
            self.recentPaths = recentPaths
            self.limit = limit
        }
    }

    public static func folderResults(
        _ query: FolderQuery,
        fileSystem: FileSystemProbe = .live
    ) -> [FolderEntry] {
        if query.needle.isEmpty {
            return emptyQueryResults(query, fileSystem: fileSystem)
        }
        return FolderMatcher.rank(
            query: query.needle,
            entries: query.entries,
            usage: query.usage,
            home: query.home,
            limit: query.limit
        )
    }

    /// Results for a bare "/": recent folders first, then the most used ones.
    private static func emptyQueryResults(
        _ query: FolderQuery,
        fileSystem: FileSystemProbe
    ) -> [FolderEntry] {
        var seenPaths = Set<String>()
        var list: [FolderEntry] = []

        // One pass instead of a 100k-entry dictionary: only the (≤50) recent paths matter.
        let recentSet = Set(query.recentPaths)
        var entriesByPath: [String: FolderEntry] = [:]
        for entry in query.entries where recentSet.contains(entry.url.path) {
            if entriesByPath[entry.url.path] == nil {
                entriesByPath[entry.url.path] = entry
            }
        }

        for path in query.recentPaths {
            if let entry = entriesByPath[path] {
                if seenPaths.insert(entry.id).inserted {
                    list.append(entry)
                    if list.count == query.limit {
                        return list
                    }
                }
            } else if let isDirectory = fileSystem.kind(path) {
                let url = URL(fileURLWithPath: path, isDirectory: isDirectory)
                let name = url.lastPathComponent.isEmpty ? path : url.lastPathComponent
                let entry = FolderEntry(name: name, url: url, isDirectory: isDirectory)
                if seenPaths.insert(entry.id).inserted {
                    list.append(entry)
                    if list.count == query.limit {
                        return list
                    }
                }
            }
        }

        let usedFolders = query.entries
            .filter { (query.usage[$0.id] ?? 0) > 0 }
            .sorted {
                let lc = query.usage[$0.id] ?? 0
                let rc = query.usage[$1.id] ?? 0
                if lc != rc {
                    return lc > rc
                }
                return $0.url.path.localizedCaseInsensitiveCompare($1.url.path) == .orderedAscending
            }

        for folder in usedFolders where seenPaths.insert(folder.id).inserted {
            list.append(folder)
            if list.count == query.limit {
                return list
            }
        }

        return list
    }
}
