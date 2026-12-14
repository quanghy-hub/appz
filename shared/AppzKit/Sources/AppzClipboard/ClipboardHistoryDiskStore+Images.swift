import AppKit
import Foundation
import os.log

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
                if isSimulatedImageWriteFailure {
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

    /// Marks an image file as pending deletion (cleared-entry undo window). The file stays on disk
    /// and is excluded from orphan sweeps until flushed or cancelled.
    func stageImageFileForDeletion(fileName: String) {
        pendingLock.lock()
        pendingDeleteFileNames.insert(fileName)
        pendingLock.unlock()
    }

    func cancelStagedImageDeletion(fileName: String) {
        pendingLock.lock()
        pendingDeleteFileNames.remove(fileName)
        pendingLock.unlock()
    }

    /// Deletes previously staged files for real, asynchronously on the IO queue.
    func flushStagedImageDeletions(fileNames: [String]) {
        pendingLock.lock()
        pendingDeleteFileNames.subtract(fileNames)
        pendingLock.unlock()
        guard !fileNames.isEmpty else { return }
        let fm = fileManager
        ioQueue.async { [weak self] in
            guard let self else { return }
            for fileName in fileNames {
                let url = imageURL(for: fileName)
                do {
                    try fm.removeItem(at: url)
                } catch {
                    let nsError = error as NSError
                    if nsError.domain == NSCocoaErrorDomain, nsError.code == NSFileNoSuchFileError { continue }
                    os_log(.error, log: clipboardLog, "Failed to flush staged image deletion for %{public}@: %{public}@", fileName, error.localizedDescription)
                }
            }
        }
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

    /// Sweeps orphaned image files. Coalesced: repeated saves while a sweep is already
    /// queued/executing only update the pending valid-name set instead of enqueueing
    /// another full directory enumeration each save.
    func cleanupOrphanedImages(validImageNames: Set<String>) {
        pendingLock.lock()
        pendingOrphanCleanupNames = validImageNames
        let alreadyScheduled = isOrphanCleanupScheduled
        if !alreadyScheduled {
            isOrphanCleanupScheduled = true
        }
        pendingLock.unlock()
        guard !alreadyScheduled else { return }

        let imageDir = imageDirectory
        let fm = fileManager
        ioQueue.async { [weak self] in
            guard let self else { return }
            pendingLock.lock()
            isOrphanCleanupScheduled = false
            // Files staged for pending deletion (undo window) are not orphans yet — keep them.
            let validNames = (pendingOrphanCleanupNames ?? validImageNames).union(pendingDeleteFileNames)
            pendingOrphanCleanupNames = nil
            pendingLock.unlock()
            guard let enumerator = fm.enumerator(at: imageDir, includingPropertiesForKeys: nil) else { return }
            for case let fileURL as URL in enumerator {
                let fileName = fileURL.lastPathComponent
                if !validNames.contains(fileName) {
                    try? fm.removeItem(at: fileURL)
                }
            }
        }
    }
}
