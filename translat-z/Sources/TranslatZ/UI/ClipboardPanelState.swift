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
}
