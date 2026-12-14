import AppKit
import Foundation
import os.log

/// Count/byte limits and ordering of the in-memory item list.
extension ClipboardHistoryStore {
    @discardableResult
    func enforceLimit() -> [ClipboardHistoryItem] {
        let countRemoved = enforceCountLimit()
        let byteRemoved = enforceByteLimit()
        sortItems()
        return countRemoved + byteRemoved
    }

    @discardableResult
    func enforceCountLimit() -> [ClipboardHistoryItem] {
        let unpinned = items.filter { !$0.isPinned }.sorted {
            ($0.lastUsedAt ?? $0.createdAt) > ($1.lastUsedAt ?? $1.createdAt)
        }
        guard unpinned.count > limit else {
            return []
        }

        let idsToRemove = Set(unpinned.dropFirst(limit).map(\.id))
        let removedItems = items.filter { idsToRemove.contains($0.id) }
        items.removeAll { idsToRemove.contains($0.id) }
        return removedItems
    }

    /// Evicts the oldest *unpinned image* entries until total image bytes fit the cap.
    /// Only image entries with a positive byte size are byte-cap candidates — text/file entries are
    /// never evicted for byte pressure. Pinned images count toward the budget but are never evicted;
    /// if pinned images alone exceed the cap, nothing more is pruned (logged once).
    @discardableResult
    func enforceByteLimit() -> [ClipboardHistoryItem] {
        let imageItems = items.filter { $0.kind == .image }
        var totalBytes = imageItems.reduce(0) { $0 + imageByteCount(for: $1) }
        guard totalBytes > maximumTotalImageBytes else {
            return []
        }

        let pinnedBytes = imageItems.filter(\.isPinned).reduce(0) { $0 + imageByteCount(for: $1) }
        guard pinnedBytes <= maximumTotalImageBytes else {
            if !hasLoggedPinnedOverByteBudget {
                hasLoggedPinnedOverByteBudget = true
                os_log(
                    .error,
                    log: clipboardLog,
                    "Pinned clipboard images alone (%d bytes) exceed the total image budget (%d bytes); not pruning further",
                    pinnedBytes,
                    maximumTotalImageBytes
                )
            }
            return []
        }

        let oldestUnpinnedFirst = imageItems
            .filter { !$0.isPinned && imageByteCount(for: $0) > 0 }
            .sorted { ($0.lastUsedAt ?? $0.createdAt) < ($1.lastUsedAt ?? $1.createdAt) }

        var idsToRemove = Set<UUID>()
        for item in oldestUnpinnedFirst where totalBytes > maximumTotalImageBytes {
            idsToRemove.insert(item.id)
            totalBytes -= imageByteCount(for: item)
        }

        guard !idsToRemove.isEmpty else { return [] }
        let removedItems = items.filter { idsToRemove.contains($0.id) }
        items.removeAll { idsToRemove.contains($0.id) }
        return removedItems
    }

    func sortItems() {
        items.sort {
            if $0.isPinned != $1.isPinned {
                return $0.isPinned && !$1.isPinned
            }
            let date0 = $0.lastUsedAt ?? $0.createdAt
            let date1 = $1.lastUsedAt ?? $1.createdAt
            return date0 > date1
        }
    }

    private func imageByteCount(for item: ClipboardHistoryItem) -> Int {
        if let imageByteSize = item.imageByteSize {
            return imageByteSize
        }
        guard let imageFileName = item.imageFileName else { return 0 }
        return diskStore.imageByteCount(for: imageFileName)
    }
}
