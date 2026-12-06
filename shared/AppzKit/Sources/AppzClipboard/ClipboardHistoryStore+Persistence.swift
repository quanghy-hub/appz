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
        switch diskStore.loadManifest() {
        case .missing:
            return
        case let .unreadable(detail):
            persistenceIssue = .manifestUnreadable(detail)
            return
        case let .corrupt(detail):
            persistenceIssue = .manifestCorrupt(detail)
            return
        case let .loaded(decoded):
            items = decoded.filter { item in
                guard item.kind == .image else { return true }
                guard let imageFileName = item.imageFileName else { return false }
                return diskStore.imageExists(fileName: imageFileName)
            }
            didDropItems = items.count < decoded.count
            let validImageNames = Set(items.compactMap(\.imageFileName))
            diskStore.cleanupOrphanedImages(validImageNames: validImageNames)
        }

        let removedItems = enforceLimit()
        if didDropItems || !removedItems.isEmpty {
            save { [weak self] in
                self?.removeImageFiles(for: removedItems)
            }
        }
    }

    func save(afterSuccessfulWrite: (@MainActor @Sendable () -> Void)? = nil) {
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
        // Sweep orphans on every save/trim (not just load) so entries removed from the manifest can never
        // leave their image files behind on disk.
        diskStore.cleanupOrphanedImages(validImageNames: Set(items.compactMap(\.imageFileName)))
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
