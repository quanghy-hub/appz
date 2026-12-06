import AppKit

/// Cached folder icons.
///
/// `NSWorkspace.shared.icon(forFile:)` hits the disk/LaunchServices on every call, and
/// SwiftUI re-evaluates body on each keystroke, so the icon used to be rebuilt constantly.
@MainActor
enum FolderIconCache {
    static let countLimit = 200
    static let iconSize = NSSize(width: 28, height: 28)

    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = countLimit
        return cache
    }()

    static func icon(forPath path: String) -> NSImage {
        let key = NSString(string: path)
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let image = NSWorkspace.shared.icon(forFile: path)
        image.size = iconSize
        cache.setObject(image, forKey: key)
        return image
    }

    static func removeAll() {
        cache.removeAllObjects()
    }
}
