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
    @FocusState private var isSearchFocused: Bool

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
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(filteredItems) { item in
                                ClipboardHistoryRow(
                                    item: item,
                                    image: store.cachedThumbnail(for: item),
                                    fontSize: appSettings.clipzFontSize,
                                    selectionNumber: selectionLookup.selectionNumber(for: item),
                                    isFocused: state.focusedItemID == item.id,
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
                                .id(item.id)
                            }
                        }
                        .padding(.vertical, 5)
                    }
                    .background(ClipZScrollViewChrome())
                    .onChange(of: state.focusedItemID) { _, focusedItemID in
                        guard let focusedItemID else { return }
                        withAnimation(.easeInOut(duration: 0.12)) {
                            proxy.scrollTo(focusedItemID, anchor: .center)
                        }
                    }
                }
            }

            footer
        }
        .frame(
            minWidth: UIConstants.Panel.clipboardMinWidth,
            maxWidth: .infinity,
            minHeight: UIConstants.Panel.clipboardMinHeight,
            maxHeight: .infinity
        )
        .background(MacVisualEffectView().cornerRadius(UIConstants.Layout.cornerRadius))
        .background(PanelKeyMonitor(handler: handleKeyEvent))
        .onAppear {
            state.reconcileFocus(with: filteredItems)
        }
        .onChange(of: filteredItems.map(\.id)) { _, _ in
            state.reconcileFocus(with: filteredItems)
        }
    }

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        let items = filteredItems
        let textView = panel?.firstResponder as? NSTextView
        let isEditingSearch = isSearchFocused || textView != nil
        guard let command = ClipboardPanelKeyboard.command(
            keyCode: event.keyCode,
            modifiers: event.modifierFlags,
            isEditingSearch: isEditingSearch,
            hasMarkedText: textView?.hasMarkedText() ?? false
        ) else {
            return false
        }

        switch command {
        case let .moveFocus(offset):
            isSearchFocused = false
            state.moveFocus(by: offset, in: items)
        case .pasteFocused:
            guard let item = state.focusedItem(in: items) else { return false }
            paste(item)
        case .pasteFocusedPlain:
            guard let item = state.focusedItem(in: items) else { return false }
            pastePlain(item)
        case .copyFocused:
            guard let item = state.focusedItem(in: items) else { return false }
            copyFocused(item)
        case .previewFocused:
            guard let item = state.focusedItem(in: items) else { return false }
            preview(item)
        case let .toggleSelection(index):
            state.toggleSelection(at: index, in: items)
        case .focusSearch:
            isSearchFocused = true
        case .close:
            isSearchFocused = false
            panel?.orderOut(nil)
        }
        return true
    }

    private var header: some View {
        ClipboardPanelHeader(
            searchText: Binding(get: { state.searchText }, set: { state.searchText = $0 }),
            activeFilter: Binding(get: { state.activeFilter }, set: { state.activeFilter = $0 }),
            activeScreenTool: state.activeScreenTool,
            selectedCount: selectedItems.count,
            searchFocus: $isSearchFocused,
            runScreenTool: { runScreenTool($0) },
            pasteSelection: { pasteSelection() }
        )
    }

    private var footer: some View {
        ClipboardPanelFooter(store: store) {
            panel?.orderOut(nil)
        }
    }

    private var hasActiveFilters: Bool {
        !state.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || state.activeFilter != nil
    }

    private var emptyStateMessage: String {
        if !appSettings.enableClipboardHistory {
            return L10n.string("clipz.empty.historyDisabled")
        }
        let hasSearch = !state.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasSearch, let filter = state.activeFilter {
            return L10n.format("clipz.empty.noMatchesForFilter %@", filter.title)
        }
        if hasSearch {
            return L10n.string("clipz.empty.noMatches")
        }
        if let filter = state.activeFilter {
            return L10n.format("clipz.empty.noItemsForFilter %@", filter.title)
        }
        return L10n.string("clipz.empty.noItems")
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Text(emptyStateMessage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            if hasActiveFilters {
                Button {
                    state.searchText = ""
                    state.activeFilter = nil
                } label: {
                    Text(L10n.string("clipz.empty.clearFilters"))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
