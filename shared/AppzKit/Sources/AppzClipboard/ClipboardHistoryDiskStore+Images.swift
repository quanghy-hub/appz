import AppKit
import Foundation

public extension ClipboardHistoryDiskStore {
    func image(for fileName: String) -> NSImage? {
        if let image = NSImage(contentsOf: imageURL(for: fileName)) {
            return image
        }
        pendingLock.lock()
        defer { pendingLock.unlock() }
        if let data = pendingImageData[fileName] {
            return NSImage(data: data)
        }
        return nil
    }

    func thumbnail(for fileName: String, maxPixelSize: CGFloat) -> NSImage? {
        if let thumb = ClipboardImageThumbnailLoader.thumbnail(
            at: imageURL(for: fileName),
            maxPixelSize: maxPixelSize
        ) {
            return thumb
        }
        pendingLock.lock()
        defer { pendingLock.unlock() }
        if let data = pendingImageData[fileName],
           let image = NSImage(data: data)
        {
            return image
        }
        return nil
    }

    func loadThumbnailAsync(fileName: String, maxPixelSize: CGFloat, completion: @escaping @Sendable (NSImage?) -> Void) {
        let url = imageURL(for: fileName)
        ioQueue.async {
            let image = ClipboardImageThumbnailLoader.thumbnail(
                at: url,
                maxPixelSize: maxPixelSize
            )
            completion(image)
        }
    }

    func imageData(for fileName: String) -> Data? {
        if let data = try? Data(contentsOf: imageURL(for: fileName)) {
            return data
        }
        pendingLock.lock()
        defer { pendingLock.unlock() }
        return pendingImageData[fileName]
    }

    func writeImageData(_ data: Data, fileName: String) throws {
        _ = createDirectories()
        let url = imageURL(for: fileName)
        try data.write(to: url, options: .atomic)
        setPermissions(0o600, atPath: url.path)
    }

    func writeImageDataAsync(
        _ data: Data,
        fileName: String,
        completion: (@MainActor @Sendable (ClipboardHistoryPersistenceIssue?) -> Void)? = nil
    ) {
        pendingLock.lock()
        pendingImageData[fileName] = data
        pendingLock.unlock()

        let url = imageURL(for: fileName)
        let fm = fileManager
        ioQueue.async { [weak self] in
            guard let self else { return }
            if let dirIssue = createDirectories() {
                pendingLock.lock()
                pendingImageData.removeValue(forKey: fileName)
                pendingLock.unlock()
                Task { @MainActor in
                    completion?(dirIssue)
                }
                return
            }

            do {
                if simulateImageWriteFailure {
                    throw CocoaError(.fileWriteNoPermission)
                }
                try data.write(to: url, options: .atomic)
                setPermissions(0o600, atPath: url.path)
                pendingLock.lock()
                pendingImageData.removeValue(forKey: fileName)
                pendingLock.unlock()
                Task { @MainActor in
                    completion?(nil)
                }
            } catch {
                pendingLock.lock()
                pendingImageData.removeValue(forKey: fileName)
                pendingLock.unlock()
                Task { @MainActor in
                    completion?(.storageDirectoryUnavailable(error.localizedDescription))
                }
            }
        }
    }

    func imageExists(fileName: String) -> Bool {
        if fileManager.fileExists(atPath: imageURL(for: fileName).path) {
            return true
        }
        pendingLock.lock()
        defer { pendingLock.unlock() }
        return pendingImageData[fileName] != nil
    }

    func removeImageFile(fileName: String) -> ClipboardHistoryPersistenceIssue? {
        let url = imageURL(for: fileName)
        guard fileManager.fileExists(atPath: url.path) else {
            return nil
        }
        do {
            try fileManager.removeItem(at: url)
            return nil
        } catch {
            let nsError = error as NSError
            if nsError.domain == NSCocoaErrorDomain, nsError.code == NSFileNoSuchFileError {
                return nil
            }
            return .imageCleanupFailed(error.localizedDescription)
        }
    }

    func imageURL(for fileName: String) -> URL {
        imageDirectory.appendingPathComponent(fileName)
    }

    /// Stage image bytes before they are written so byte-cap accounting sees the size immediately.
    func stageImageData(_ data: Data, fileName: String) {
        pendingLock.lock()
        pendingImageData[fileName] = data
        pendingLock.unlock()
    }

    func discardPendingImageData(fileName: String) {
        pendingLock.lock()
        pendingImageData.removeValue(forKey: fileName)
        pendingLock.unlock()
    }

    /// Size of the stored image in bytes, falling back to pending in-memory data before the write lands.
    func imageByteCount(for fileName: String) -> Int {
        let url = imageURL(for: fileName)
        if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
           let fileSize = values.fileSize
        {
            return fileSize
        }
        pendingLock.lock()
        defer { pendingLock.unlock() }
        return pendingImageData[fileName]?.count ?? 0
    }

    func cleanupOrphanedImages(validImageNames: Set<String>) {
        let imageDir = imageDirectory
        let fm = fileManager
        ioQueue.async {
            guard let enumerator = fm.enumerator(at: imageDir, includingPropertiesForKeys: nil) else { return }
            for case let fileURL as URL in enumerator {
                let fileName = fileURL.lastPathComponent
                if !validImageNames.contains(fileName) {
                    try? fm.removeItem(at: fileURL)
                }
            }
        }
    }
}
