import AppzClipboard
import Foundation

struct ClipboardBatchPastePlan: Equatable {
    static func shouldPasteSequentially(_ contents: [ClipboardContent]) -> Bool {
        if contents.count <= 1 {
            return false
        }

        let isAllText = contents.allSatisfy {
            if case .text = $0 {
                return true
            }
            return false
        }
        if isAllText {
            return false
        }

        let isAllFileURLs = contents.allSatisfy {
            if case .fileURL = $0 {
                return true
            }
            return false
        }
        if isAllFileURLs {
            return false
        }

        return true
    }

    static func orderedPairs(
        for items: [ClipboardHistoryItem],
        contentProvider: (ClipboardHistoryItem) -> ClipboardContent?
    ) -> [(ClipboardHistoryItem, ClipboardContent)] {
        items.compactMap { item in
            contentProvider(item).map { (item, $0) }
        }
    }
}
