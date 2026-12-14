import AppKit
import Foundation

/// Manifest/disk persistence lifecycle of the history store.
extension ClipboardHistoryStore {
    func createStorageDirectories() {
        if let issue = diskStore.createDirectories() {
            persistenceIssue = issue
        }
    }

    func load() {
        var didDropItems = false
        var skipOrphanSweep = false
        switch diskStore.loadManifest() {
        case .missing:
            return
        case let .unreadable(detail):
            persistenceIssue = .manifestUnreadable(detail)
            return
        case let .corrupt(detail):
            persistenceIssue = .manifestCorrupt(detail)
            return
        case let .partiallyLoaded(decoded, skippedCount):
            // Some items were corrupt and skipped (original backed up by the disk store). Keep the rest,
            // but do NOT sweep orphan images — the skipped items' files may be needed for manual recovery.
            persistenceIssue = .manifestCorrupt("Skipped \(skippedCount) corrupt item(s); the rest of the history was kept")
            skipOrphanSweep = true
            didDropItems = true
            items = decoded.filter { item in
                guard item.kind == .image else { return true }
                guard let imageFileName = item.imageFileName else { return false }
                return diskStore.imageExists(fileName: imageFileName)
            }
            for index in items.indices where items[index].imageByteSize == nil {
                if let fileName = items[index].imageFileName {
                    items[index].imageByteSize = diskStore.imageByteCount(for: fileName)
                }
            }
        case let .loaded(decoded):
            items = decoded.filter { item in
                guard item.kind == .image else { return true }
                guard let imageFileName = item.imageFileName else { return false }
                return diskStore.imageExists(fileName: imageFileName)
            }
            didDropItems = items.count < decoded.count
            // Backfill byte sizes for manifests written before `imageByteSize` existed.
            var didBackfillByteSizes = false
            for index in items.indices where items[index].imageByteSize == nil {
                if let fileName = items[index].imageFileName {
                    items[index].imageByteSize = diskStore.imageByteCount(for: fileName)
                    didBackfillByteSizes = items[index].imageByteSize != nil
                }
            }
            if didBackfillByteSizes, !didDropItems {
                didDropItems = true
            }
            let validImageNames = Set(items.compactMap(\.imageFileName))
            diskStore.cleanupOrphanedImages(validImageNames: validImageNames)
        }

        let removedItems = enforceLimit()
        if didDropItems || !removedItems.isEmpty {
            save(afterSuccessfulWrite: { [weak self] in
                self?.removeImageFiles(for: removedItems)
            }, sweepOrphans: !skipOrphanSweep)
        }
    }

    func save(afterSuccessfulWrite: (@MainActor @Sendable () -> Void)? = nil, sweepOrphans: Bool = true) {
        let immediateIssue = diskStore.writeManifest(items: items) { [weak self] issue in
            guard let self else { return }
            if let issue {
                persistenceIssue = issue
            } else {
                afterSuccessfulWrite?()
            }
        }
        if let immediateIssue {
            persistenceIssue = immediateIssue
        }
        // Sweep orphans on save/trim (not just load) so entries removed from the manifest can never
        // leave their image files behind on disk. The disk store coalesces repeat sweeps.
        // Skipped after a corrupt/partial load so skipped items' files survive for manual recovery.
        if sweepOrphans {
            diskStore.cleanupOrphanedImages(validImageNames: Set(items.compactMap(\.imageFileName)))
        }
    }

    func removeImageFile(for item: ClipboardHistoryItem) {
        guard let imageFileName = item.imageFileName else { return }
        if let issue = diskStore.removeImageFile(fileName: imageFileName) {
            persistenceIssue = issue
        }
    }

    func removeImageFiles(for items: [ClipboardHistoryItem]) {
        items.forEach(removeImageFile)
    }
}
