import AppKit

/// Shared LRU-bounded cache of Finder icons for any file path (app bundles, folders, files).
///
/// `NSWorkspace.shared.icon(forFile:)` hits the disk/LaunchServices on every call, and SwiftUI
/// re-evaluates bodies constantly, so resolving one icon per row without a cache is a disk hit
/// per render. Apps that render rows statelessly use ``shared``; apps that own a view model can
/// inject their own instance with a chosen `limit`.
@MainActor
public final class AppzFileIconCache {
    /// Default cache bound, matching the per-app caches this replaces.
    public static let defaultLimit = 200
    /// Default rendered icon size.
    public static let defaultSize = NSSize(width: 28, height: 28)

    /// Process-wide cache for stateless call sites (SwiftUI rows).
    public static let shared = AppzFileIconCache(limit: defaultLimit)

    private let cache = NSCache<NSString, NSImage>()
    private let iconSize: NSSize

    public init(limit: Int, size: NSSize = AppzFileIconCache.defaultSize) {
        cache.countLimit = limit
        iconSize = size
    }

    public func icon(forPath path: String) -> NSImage {
        let key = NSString(string: path)
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let image = NSWorkspace.shared.icon(forFile: path)
        image.size = iconSize
        cache.setObject(image, forKey: key)
        return image
    }
}
