import AppKit
import Foundation
import os.log

/// Adding new entries to the history.
extension ClipboardHistoryStore {
    func addText(_ rawText: String, origin: ClipboardHistoryOrigin) {
        guard let text = ClipboardHistoryItemFactory.normalizedText(rawText) else { return }

        let hash = ClipboardHistoryItemFactory.textHash(text, origin: origin)
        if bumpExistingItem(withHash: hash) {
            return
        }

        items.insert(ClipboardHistoryItemFactory.textItem(text: text, origin: origin, isTruncated: rawText.count > 50000), at: 0)
        let removedItems = enforceLimit()
        save { [weak self] in
            self?.removeImageFiles(for: removedItems)
        }
    }

    func addImage(_ image: NSImage, data rawData: Data?) {
        guard let data = rawData ?? image.clipboardPNGData,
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
        }
        save { [weak self] in
            self?.removeImageFiles(for: removedItems)
        }

        // If the byte/count cap immediately evicted the new item, do not write its file (it would be an orphan).
        guard newItemSurvived else { return }

        diskStore.writeImageDataAsync(data, fileName: fileName) { [weak self] issue in
            guard let self else { return }
            if let issue {
                persistenceIssue = issue
                items.removeAll { $0.id == itemID }
                save()
            }
        }
    }

    func addFileURL(_ url: URL, isDirectory: Bool) {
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

    func bumpExistingItem(withHash hash: String) -> Bool {
        guard let index = items.firstIndex(where: { $0.contentHash == hash }) else {
            return false
        }

        items[index].lastUsedAt = Date()
        sortItems()
        save()
        return true
    }
}
