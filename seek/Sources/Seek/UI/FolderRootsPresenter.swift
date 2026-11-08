import Foundation

/// A protocol that abstracts opening a folder picker dialog.
/// The live implementation opens an `NSOpenPanel`; test doubles return a preset URL list.
protocol FolderPicker {
    /// Present the picker. The closure receives the selected URLs (empty if cancelled).
    @MainActor func pick(completion: @escaping @MainActor ([URL]) -> Void)
}

// MARK: - Presenter

/// Pure message-formatting logic for `FolderRootChange` results.
enum FolderRootsPresenter {
    /// Returns a short status string for the given change results, or `nil` if
    /// everything was added cleanly (all `.added`).
    ///
    /// Multiple distinct messages are joined with `" · "`.
    static func message(for changes: [FolderRootChange], home: String = NSHomeDirectory()) -> String? {
        guard !changes.isEmpty else { return nil }

        var parts: [String] = []
        var addedCount = 0
        var hasDuplicate = false
        var coveredPaths: [String] = []
        var replacedCounts: [Int] = []
        var hasNotADirectory = false

        for change in changes {
            switch change {
            case .added:
                addedCount += 1
            case .duplicate:
                hasDuplicate = true
            case let .coveredByExisting(path):
                let abbr = abbreviatedParentPath(of: path, home: home)
                if !coveredPaths.contains(abbr) {
                    coveredPaths.append(abbr)
                }
            case let .replacedChildren(list):
                replacedCounts.append(list.count)
            case .notADirectory:
                hasNotADirectory = true
            }
        }

        if addedCount > 0 {
            parts.append("Đã thêm")
        }
        if hasDuplicate {
            parts.append("Thư mục đã có trong danh sách")
        }
        for path in coveredPaths {
            parts.append("Đã nằm trong \(path)")
        }
        for count in replacedCounts {
            parts.append("Đã gộp \(count) thư mục con")
        }
        if hasNotADirectory {
            parts.append("Không phải thư mục")
        }

        // De-duplicate while preserving order
        var seen = Set<String>()
        let deduped = parts.filter { seen.insert($0).inserted }

        guard !deduped.isEmpty else { return nil }
        // If only "Đã thêm" and nothing else, return nil (clean success)
        if deduped == ["Đã thêm"] {
            return nil
        }
        return deduped.joined(separator: " · ")
    }
}
