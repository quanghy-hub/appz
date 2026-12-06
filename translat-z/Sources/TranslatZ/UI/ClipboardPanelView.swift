import AppKit
import AppzClipboard
import AppzUI
import SwiftUI

struct ClipboardPanelView: View {
    @ObservedObject var store: ClipboardHistoryStore
    @ObservedObject var clipboardManager: ClipboardManager
    @ObservedObject var appSettings: AppSettings
    let pasteTargetProcessIdentifier: pid_t?
    weak var panel: NSPanel?

    /// StateObject keeps the search text, filter and selection alive when SwiftUI re-creates this struct.
    @StateObject var state: ClipboardPanelState

    init(
        store: ClipboardHistoryStore,
        clipboardManager: ClipboardManager,
        appSettings: AppSettings,
        pasteTargetProcessIdentifier: pid_t?,
        panel: NSPanel?,
        state: ClipboardPanelState? = nil
    ) {
        self.store = store
        self.clipboardManager = clipboardManager
        self.appSettings = appSettings
        self.pasteTargetProcessIdentifier = pasteTargetProcessIdentifier
        self.panel = panel
        _state = StateObject(wrappedValue: state ?? ClipboardPanelState())
    }

    var filteredItems: [ClipboardHistoryItem] {
        let filter = ClipboardItemFilter(searchText: state.searchText, filter: state.activeFilter)
        return filter.filter(store.items)
    }

    var selectedItems: [ClipboardHistoryItem] {
        ClipboardSelectionLookup.selectedItems(from: store.items, selectedIDs: state.selectedItemIDs)
    }

    var body: some View {
        let selectionLookup = ClipboardSelectionLookup(selectedItemIDs: state.selectedItemIDs)

        return VStack(spacing: 0) {
            header

            if filteredItems.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredItems) { item in
                            ClipboardHistoryRow(
                                item: item,
                                image: store.cachedThumbnail(for: item),
                                fontSize: appSettings.clipzFontSize,
                                selectionNumber: selectionLookup.selectionNumber(for: item),
                                toggleSelectionAction: { toggleSelection(for: item) },
                                pasteAction: { paste(item) },
                                searchAction: { search(item) },
                                moveAction: { move(item) },
                                translateAction: { translate(item) },
                                pinAction: { store.togglePin(item) },
                                deleteAction: { delete(item) },
                                ocrAction: { runOCR(for: item) },
                                isOCRRunning: state.activeOCRItemID == item.id,
                                previewAction: { preview(item) },
                                asyncImageLoader: { await store.thumbnail(for: item) }
                            )
                        }
                    }
                    .padding(.vertical, 5)
                }
                .background(ClipZScrollViewChrome())
            }

            footer
        }
        .frame(minWidth: 360, maxWidth: .infinity, minHeight: 320, maxHeight: .infinity)
        .background(MacVisualEffectView().cornerRadius(12))
    }

    private var header: some View {
        ClipboardPanelHeader(
            searchText: Binding(get: { state.searchText }, set: { state.searchText = $0 }),
            activeFilter: Binding(get: { state.activeFilter }, set: { state.activeFilter = $0 }),
            activeScreenTool: state.activeScreenTool,
            selectedCount: selectedItems.count,
            runScreenTool: { runScreenTool($0) },
            pasteSelection: { pasteSelection() }
        )
    }

    private var footer: some View {
        ClipboardPanelFooter(store: store) {
            panel?.orderOut(nil)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            Text(state.searchText.isEmpty ? L10n.string("clipz.empty.noItems") : L10n.string("clipz.empty.noMatches"))
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
