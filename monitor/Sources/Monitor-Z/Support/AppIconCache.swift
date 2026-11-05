import AppKit

/// G5: Thin @MainActor icon cache keyed by (pid, bundleID) so SwiftUI renders do not hit
/// NSRunningApplication / NSWorkspace on every pass.
@MainActor
final class AppIconCache {
    typealias Loader = (_ processID: pid_t?, _ bundleIdentifier: String?) -> NSImage?

    static let shared = AppIconCache()

    private struct Key: Hashable {
        let pid: pid_t?
        let bundleID: String?
    }

    private var cache: [Key: NSImage] = [:]
    private let maxSize: Int

    /// Injectable loader closure; production default uses NSRunningApplication + NSWorkspace.
    var loader: Loader

    init(
        maxSize: Int = 200,
        loader: Loader? = nil
    ) {
        self.maxSize = maxSize
        self.loader = loader ?? { processID, bundleIdentifier in
            if let pid = processID,
               let image = NSRunningApplication(processIdentifier: pid)?.icon
            {
                return image
            }
            if let bundleID = bundleIdentifier,
               let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            {
                return NSWorkspace.shared.icon(forFile: appURL.path)
            }
            return nil
        }
    }

    /// Returns a cached icon or calls the loader and caches the result.
    /// Returns nil when the loader also returns nil (e.g. invalid pid, unknown bundle).
    func icon(processID: pid_t?, bundleIdentifier: String?) -> NSImage? {
        let key = Key(pid: processID, bundleID: bundleIdentifier)
        if let cached = cache[key] {
            return cached
        }
        guard let image = loader(processID, bundleIdentifier) else { return nil }
        // Evict oldest entry when at capacity (simple FIFO via re-creation)
        if cache.count >= maxSize {
            cache.removeAll()
        }
        cache[key] = image
        return image
    }

    /// Remove all cached entries (e.g. on audio session refresh).
    func evictAll() {
        cache.removeAll()
    }
}
