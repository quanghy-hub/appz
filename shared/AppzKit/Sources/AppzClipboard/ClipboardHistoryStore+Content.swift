import AppKit
import Foundation
import os.log

/// Adding new entries to the history.
extension ClipboardHistoryStore {
    func addText(_ rawText: String, origin: ClipboardHistoryOrigin) {
        guard !rawText.isEmpty else { return }
        expireUndoClear()

        // Hash the FULL raw text (factory truncates only the stored copy), so texts differing
        // after 50k chars do not collide. Hash is content-only (no origin prefix).
        let hash = ClipboardHistoryItemFactory.textHash(rawText, origin: origin)
        if bumpExistingItem(withHash: hash, origin: origin) {
            return
        }
        // Migrate pre-fix items (origin-prefixed hash of the truncated text) instead of duplicating them.
        let truncatedText = String(rawText.prefix(50000))
        for legacyOrigin in [origin, origin == .clipboard ? ClipboardHistoryOrigin.ocr : ClipboardHistoryOrigin.clipboard] {
            let legacyHash = ClipboardHistoryItemFactory.legacyTextHash(truncatedText, origin: legacyOrigin)
            if bumpExistingItem(withHash: legacyHash, origin: origin, migratedHash: hash) {
                return
            }
        }

        items.insert(ClipboardHistoryItemFactory.textItem(text: rawText, origin: origin, isTruncated: rawText.count > 50000), at: 0)
        let removedItems = enforceLimit()
        save { [weak self] in
            self?.removeImageFiles(for: removedItems)
        }
    }

    func addImage(_ image: NSImage, data rawData: Data?) {
        expireUndoClear()
        guard let data = rawData ?? image.pngData,
              !data.isEmpty
        else {
            return
        }

        guard data.count <= maximumImageBytes else {
            // Reject oversized images instead of letting a single copy consume the whole history budget.
            os_log(
                .error,
                log: clipboardLog,
                "Skipping clipboard image of %d bytes: exceeds per-image cap of %d bytes",
                data.count,
                maximumImageBytes
            )
            return
        }

        let hash = ClipboardHistoryItemFactory.imageHash(data)
        if bumpExistingItem(withHash: hash) {
            return
        }

        let fileName = "\(UUID().uuidString).png"

        let newItem = ClipboardHistoryItemFactory.imageItem(image: image, data: data, fileName: fileName)
        let itemID = newItem.id

        items.insert(newItem, at: 0)
        // Stage the bytes so the byte-cap accounting counts this image before the async write lands.
        diskStore.stageImageData(data, fileName: fileName)
        let removedItems = enforceLimit()
        let newItemSurvived = items.contains { $0.id == itemID }
        if !newItemSurvived {
            diskStore.discardPendingImageData(fileName: fileName)
            save { [weak self] in
                self?.removeImageFiles(for: removedItems)
            }
            return
        }

        // Write the IMAGE FILE first, then enqueue the manifest save (serial IO queue), so the
        // manifest never references a file that has not landed yet.
        diskStore.writeImageDataAsync(data, fileName: fileName) { [weak self] issue in
            guard let self else { return }
            if let issue {
                persistenceIssue = issue
                items.removeAll { $0.id == itemID }
                save()
            }
        }
        save { [weak self] in
            self?.removeImageFiles(for: removedItems)
        }
    }

    func addFileURL(_ url: URL, isDirectory: Bool) {
        expireUndoClear()
        let normalizedURL = url.standardizedFileURL
        let path = normalizedURL.path
        guard !path.isEmpty else { return }

        let hash = ClipboardHistoryItemFactory.fileHash(path: path, isDirectory: isDirectory)
        if bumpExistingItem(withHash: hash) {
            return
        }

        let displayName = diskStore.displayName(atPath: path)
        items.insert(
            ClipboardHistoryItemFactory.fileItem(
                path: path,
                displayName: displayName,
                isDirectory: isDirectory
            ),
            at: 0
        )
        let removedItems = enforceLimit()
        save { [weak self] in
            self?.removeImageFiles(for: removedItems)
        }
    }

    func bumpExistingItem(withHash hash: String, origin: ClipboardHistoryOrigin? = nil, migratedHash: String? = nil) -> Bool {
        guard let index = items.firstIndex(where: { $0.contentHash == hash }) else {
            return false
        }

        items[index].lastUsedAt = Date()
        // Origin is metadata only: prefer the latest origin on bump.
        if let origin, items[index].kind == .text {
            items[index].origin = origin
        }
        if let migratedHash {
            items[index].contentHash = migratedHash
        }
        sortItems()
        save()
        return true
    }
}
