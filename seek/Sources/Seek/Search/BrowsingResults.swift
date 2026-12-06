import Foundation

/// Browsing results (empty query): recently launched apps first, then whatever is running.
enum BrowsingResults {
    static func make(
        entries: [AppEntry],
        recentPaths: [String],
        running: [AppEntry],
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> [AppEntry] {
        var seenIDs = Set<String>()
        var list: [AppEntry] = []

        let entriesByPath = Dictionary(entries.map { ($0.url.path, $0) }, uniquingKeysWith: { first, _ in first })

        for path in recentPaths {
            if let entry = entriesByPath[path] {
                if seenIDs.insert(entry.id).inserted {
                    list.append(entry)
                }
            } else if fileExists(path) {
                let entry = makeEntry(from: path)
                if seenIDs.insert(entry.id).inserted {
                    list.append(entry)
                }
            }
        }

        for app in running where seenIDs.insert(app.id).inserted {
            list.append(app)
        }

        return list
    }

    /// Entry for a recent path the last scan did not see (the cache may still be empty).
    static func makeEntry(from path: String, bundleLoader: (URL) -> Bundle? = { Bundle(url: $0) }) -> AppEntry {
        let url = URL(fileURLWithPath: path)
        let display = FileManager.default.displayName(atPath: path)
        let name = display.hasSuffix(".app") ? String(display.dropLast(4)) : display
        let fileName = url.deletingPathExtension().lastPathComponent
        let bundleID = bundleLoader(url)?.bundleIdentifier
        return AppEntry(
            name: name.isEmpty ? fileName : name,
            fileName: fileName,
            url: url,
            bundleID: bundleID
        )
    }
}
