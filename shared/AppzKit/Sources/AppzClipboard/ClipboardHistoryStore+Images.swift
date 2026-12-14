import AppKit
import Foundation

/// Reads back image entries: full-size images and (cached) thumbnails.
public extension ClipboardHistoryStore {
    func image(for item: ClipboardHistoryItem) -> NSImage? {
        guard let imageFileName = item.imageFileName else { return nil }
        return diskStore.image(for: imageFileName)
    }

    func cachedThumbnail(for item: ClipboardHistoryItem, maxPixelSize: CGFloat = 96) -> NSImage? {
        guard let key = thumbnailCacheKey(for: item, maxPixelSize: maxPixelSize) else { return nil }
        return thumbnailCache.object(forKey: key)
    }

    func thumbnailCacheKey(for item: ClipboardHistoryItem, maxPixelSize: CGFloat) -> NSString? {
        guard let imageFileName = item.imageFileName else { return nil }
        return "\(imageFileName)-\(Int(maxPixelSize))" as NSString
    }

    func thumbnail(for item: ClipboardHistoryItem, maxPixelSize: CGFloat = 96) -> NSImage? {
        guard let imageFileName = item.imageFileName, let key = thumbnailCacheKey(for: item, maxPixelSize: maxPixelSize) else { return nil }
        if let cached = thumbnailCache.object(forKey: key) {
            return cached
        }
        guard let image = diskStore.thumbnail(for: imageFileName, maxPixelSize: maxPixelSize) else {
            return nil
        }
        thumbnailCache.setObject(image, forKey: key)
        return image
    }

    func thumbnail(for item: ClipboardHistoryItem, maxPixelSize: CGFloat = 96) async -> NSImage? {
        guard let imageFileName = item.imageFileName, let key = thumbnailCacheKey(for: item, maxPixelSize: maxPixelSize) else { return nil }
        if let cached = thumbnailCache.object(forKey: key) {
            return cached
        }
        let loaded = await withCheckedContinuation { continuation in
            diskStore.loadThumbnailAsync(fileName: imageFileName, maxPixelSize: maxPixelSize) { image in
                continuation.resume(returning: image)
            }
        }
        if let loaded {
            thumbnailCache.setObject(loaded, forKey: key)
        }
        return loaded
    }

}
