import AppKit

/// Small LRU-bounded cache of Finder icons: resolving one per row is a disk hit.
@MainActor
final class AppIconCache {
    private let cache = NSCache<NSString, NSImage>()

    init(limit: Int) {
        cache.countLimit = limit
    }

    func icon(for entry: AppEntry) -> NSImage {
        let key = NSString(string: entry.url.path)
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let image = NSWorkspace.shared.icon(forFile: entry.url.path)
        image.size = NSSize(width: 28, height: 28)
        cache.setObject(image, forKey: key)
        return image
    }
}
