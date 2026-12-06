import AppKit
import Foundation

/// Reads back image entries: full-size images and (cached) thumbnails.
public extension ClipboardHistoryStore {
    func image(for item: ClipboardHistoryItem) -> NSImage? {
        guard let imageFileName = item.imageFileName else { return nil }
        return diskStore.image(for: imageFileName)
    }

    func cachedThumbnail(for item: ClipboardHistoryItem, maxPixelSize: CGFloat = 96) -> NSImage? {
        guard let imageFileName = item.imageFileName else { return nil }
        let keyString = "\(imageFileName)-\(Int(maxPixelSize))"
        return thumbnailCache.object(forKey: keyString as NSString)
    }

    func thumbnail(for item: ClipboardHistoryItem, maxPixelSize: CGFloat = 96) -> NSImage? {
        guard let imageFileName = item.imageFileName else { return nil }
        let keyString = "\(imageFileName)-\(Int(maxPixelSize))"
        if let cached = thumbnailCache.object(forKey: keyString as NSString) {
            return cached
        }
        guard let image = diskStore.thumbnail(for: imageFileName, maxPixelSize: maxPixelSize) else {
            return nil
        }
        thumbnailCache.setObject(image, forKey: keyString as NSString)
        return image
    }

    func thumbnail(for item: ClipboardHistoryItem, maxPixelSize: CGFloat = 96) async -> NSImage? {
        guard let imageFileName = item.imageFileName else { return nil }
        let keyString = "\(imageFileName)-\(Int(maxPixelSize))"
        if let cached = thumbnailCache.object(forKey: keyString as NSString) {
            return cached
        }
        let loaded = await withCheckedContinuation { continuation in
            diskStore.loadThumbnailAsync(fileName: imageFileName, maxPixelSize: maxPixelSize) { image in
                continuation.resume(returning: image)
            }
        }
        if let loaded {
            thumbnailCache.setObject(loaded, forKey: keyString as NSString)
        }
        return loaded
    }

    func loadThumbnail(for item: ClipboardHistoryItem, maxPixelSize: CGFloat = 96) async -> NSImage? {
        await thumbnail(for: item, maxPixelSize: maxPixelSize)
    }
}
