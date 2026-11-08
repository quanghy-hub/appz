import Foundation

/// Returns true if `entry`'s path (or its shell-quoted form) equals `copiedPath`.
func isCopiedEntry(_ entry: FolderEntry, copiedPath: String?) -> Bool {
    guard let copiedPath else { return false }
    return entry.url.path == copiedPath
        || PathFormatter.shellQuoted(entry.url.path) == copiedPath
}

/// Which empty-state hint to display in folder mode.
enum FolderHint: Equatable {
    case typeAfterSlash
    case indexing
    case noMatch
}

/// Pure function deciding which hint row (if any) to show.
func folderHint(query: String, isIndexing: Bool, hasResults: Bool) -> FolderHint? {
    guard query.hasPrefix("/") else { return nil }
    let needle = String(query.dropFirst())
    if needle.isEmpty {
        return hasResults ? nil : (isIndexing ? .indexing : .typeAfterSlash)
    }
    if !hasResults {
        return isIndexing ? .indexing : .noMatch
    }
    return nil
}
