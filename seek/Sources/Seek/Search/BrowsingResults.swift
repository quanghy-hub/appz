import Foundation

/// Browsing results (empty query): running apps first, then recently launched apps.
enum BrowsingResults {
    /// Memoized entries for recent paths the last scan did not see, so each panel open
    /// does not reload the same bundles over and over.
    private static let cacheLock = NSLock()
    private nonisolated(unsafe) static var entryCache: [String: AppEntry] = [:]

    static func make(
        entries: [AppEntry],
        recentPaths: [String],
        running: [AppEntry],
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> [AppEntry] {
        // Cap the memo cache to the current recent set: a path that falls out of recents
        // must not keep serving its (possibly since-replaced) bundle forever.
        evictCacheKeeping(recentPaths)

        // Dedupe by path, not `id`: a running entry carries a bundleID while the catalog
        // entry for the same app may have none (`id == path`), and vice versa.
        var seenPaths = Set<String>()
        var list: [AppEntry] = []

        let entriesByPath = Dictionary(entries.map { ($0.url.path, $0) }, uniquingKeysWith: { first, _ in first })

        for app in running where seenPaths.insert(app.url.path).inserted {
            list.append(app)
        }

        for path in recentPaths {
            if let entry = entriesByPath[path] {
                if seenPaths.insert(entry.url.path).inserted {
                    list.append(entry)
                }
            } else if fileExists(path) {
                let entry = makeEntry(from: path)
                if seenPaths.insert(entry.url.path).inserted {
                    list.append(entry)
                }
            }
        }

        return list
    }

    private static func evictCacheKeeping(_ recentPaths: [String]) {
        let keep = Set(recentPaths)
        cacheLock.lock()
        entryCache = entryCache.filter { keep.contains($0.key) }
        cacheLock.unlock()
    }

    /// Entry for a recent path the last scan did not see (the cache may still be empty).
    static func makeEntry(from path: String, bundleLoader: (URL) -> Bundle? = { Bundle(url: $0) }) -> AppEntry {
        cacheLock.lock()
        let cached = entryCache[path]
        cacheLock.unlock()
        if let cached { return cached }

        let url = URL(fileURLWithPath: path)
        let entry = AppEntry(bundleURL: url, bundle: bundleLoader(url))

        cacheLock.lock()
        entryCache[path] = entry
        cacheLock.unlock()
        return entry
    }
}
