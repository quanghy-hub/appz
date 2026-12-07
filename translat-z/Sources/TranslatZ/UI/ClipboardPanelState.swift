import AppzClipboard
import Foundation

/// Mutable UI state for ClipboardPanelView.
/// Extracted into an ObservableObject so tests can read and write state
/// without relying on @State's SwiftUI-tree-only write semantics.
@MainActor
final class ClipboardPanelState: ObservableObject {
    @Published var searchText: String = ""
    @Published var activeScreenTool: ClipboardScreenTool?
    @Published var pendingPasteItemID: UUID?
    @Published var activeFilter: ClipboardPanelFilter?
    @Published var selectedItemIDs: [UUID] = []
    @Published var activeOCRItemID: UUID?
    /// Row highlighted by the keyboard (up/down arrows). Kept as an id so it survives filtering.
    @Published var focusedItemID: UUID?

    /// Keeps the keyboard focus on an item that is still visible, otherwise selects the first one.
    func reconcileFocus(with items: [ClipboardHistoryItem]) {
        if let focusedItemID, items.contains(where: { $0.id == focusedItemID }) {
            return
        }
        focusedItemID = items.first?.id
    }

    /// Moves the focused row by `offset`, clamped to the visible items.
    func moveFocus(by offset: Int, in items: [ClipboardHistoryItem]) {
        guard !items.isEmpty else {
            focusedItemID = nil
            return
        }
        let currentIndex = items.firstIndex { $0.id == focusedItemID }
        let baseIndex = currentIndex ?? (offset > 0 ? -1 : 0)
        let nextIndex = min(max(baseIndex + offset, 0), items.count - 1)
        focusedItemID = items[nextIndex].id
    }

    /// The focused item, falling back to the first visible item.
    func focusedItem(in items: [ClipboardHistoryItem]) -> ClipboardHistoryItem? {
        guard let focusedItemID else { return items.first }
        return items.first { $0.id == focusedItemID } ?? items.first
    }

    /// Toggles selection for the row at `index` (used by the 1-9 shortcuts).
    func toggleSelection(at index: Int, in items: [ClipboardHistoryItem]) {
        guard items.indices.contains(index) else { return }
        focusedItemID = items[index].id
        toggleSelection(id: items[index].id)
    }

    /// Single source of truth for selection toggling so badges always follow the same order.
    func toggleSelection(id: UUID) {
        if let index = selectedItemIDs.firstIndex(of: id) {
            selectedItemIDs.remove(at: index)
        } else {
            selectedItemIDs.append(id)
        }
    }
}
