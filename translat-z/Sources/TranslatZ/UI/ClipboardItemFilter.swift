import AppzClipboard
import Foundation

struct ClipboardItemFilter: Equatable, Sendable {
    var searchText: String
    var kind: ClipboardHistoryKind?
    var pinned: Bool?

    init(
        searchText: String = "",
        kind: ClipboardHistoryKind? = nil,
        pinned: Bool? = nil
    ) {
        self.searchText = searchText
        self.kind = kind
        self.pinned = pinned
    }

    init(
        searchText: String = "",
        filter: ClipboardPanelFilter?,
        pinned: Bool? = nil
    ) {
        self.searchText = searchText
        kind = filter.flatMap {
            switch $0 {
            case .text: return .text
            case .images: return .image
            case .file: return .file
            case .folder: return .folder
            }
        }
        self.pinned = pinned
    }

    func matches(_ item: ClipboardHistoryItem) -> Bool {
        if let pinned, item.isPinned != pinned {
            return false
        }
        if let kind, item.kind != kind {
            return false
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return true }
        if item.preview.lowercased().contains(query) {
            return true
        }
        if let text = item.text, text.lowercased().contains(query) {
            return true
        }
        return false
    }

    func filter(_ items: [ClipboardHistoryItem]) -> [ClipboardHistoryItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            if let pinned, item.isPinned != pinned {
                return false
            }
            if let kind, item.kind != kind {
                return false
            }
            if query.isEmpty {
                return true
            }
            if item.preview.lowercased().contains(query) {
                return true
            }
            if let text = item.text, text.lowercased().contains(query) {
                return true
            }
            return false
        }
    }
}

struct ClipboardSelectionLookup: Sendable {
    private let selectionIndices: [UUID: Int]

    init(selectedItemIDs: [UUID]) {
        var indices = [UUID: Int]()
        indices.reserveCapacity(selectedItemIDs.count)
        for (index, id) in selectedItemIDs.enumerated() where indices[id] == nil {
            indices[id] = index + 1
        }
        selectionIndices = indices
    }

    func selectionNumber(for id: UUID) -> Int? {
        selectionIndices[id]
    }

    func selectionNumber(for item: ClipboardHistoryItem) -> Int? {
        selectionIndices[item.id]
    }

    static func selectedItems(
        from items: [ClipboardHistoryItem],
        selectedIDs: [UUID]
    ) -> [ClipboardHistoryItem] {
        guard !selectedIDs.isEmpty else { return [] }
        let itemMap = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return selectedIDs.compactMap { itemMap[$0] }
    }
}
