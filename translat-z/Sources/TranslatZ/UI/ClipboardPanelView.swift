import AppKit
import AppzUI
import SwiftUI

struct ClipboardPanelView: View {
    @ObservedObject var store: ClipboardHistoryStore
    @ObservedObject var clipboardManager: ClipboardManager
    @ObservedObject var appSettings: AppSettings
    let pasteTargetProcessIdentifier: pid_t?
    weak var panel: NSPanel?

    @MacroFreeState private var searchText = ""
    @MacroFreeState var activeScreenTool: ClipboardScreenTool?
    @MacroFreeState var pendingPasteItemID: UUID?
    @MacroFreeState private var activeFilter: ClipboardPanelFilter?
    @MacroFreeState var selectedItemIDs: [UUID] = []
    @MacroFreeState private var activeOCRItemID: UUID?

    private var filteredItems: [ClipboardHistoryItem] {
        let filter = ClipboardItemFilter(searchText: searchText, filter: activeFilter)
        return filter.filter(store.items)
    }

    var selectedItems: [ClipboardHistoryItem] {
        ClipboardSelectionLookup.selectedItems(from: store.items, selectedIDs: selectedItemIDs)
    }

    var body: some View {
        let selectionLookup = ClipboardSelectionLookup(selectedItemIDs: selectedItemIDs)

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
                                image: store.thumbnail(for: item),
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
                                isOCRRunning: activeOCRItemID == item.id,
                                previewAction: { preview(item) }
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
            searchText: $searchText,
            activeFilter: $activeFilter,
            activeScreenTool: activeScreenTool,
            selectedCount: selectedItems.count,
            runScreenTool: runScreenTool,
            pasteSelection: pasteSelection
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
            Text(searchText.isEmpty ? "No clipboard items" : "No matches")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func paste(_ item: ClipboardHistoryItem) {
        guard pendingPasteItemID == nil else { return }
        pendingPasteItemID = item.id

        store.copy(item, using: clipboardManager)
        panel?.orderOut(nil)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            SelectionManager.pasteClipboard(into: pasteTargetProcessIdentifier)
            store.markUsed(item)
            pendingPasteItemID = nil
        }
    }

    private func toggleSelection(for item: ClipboardHistoryItem) {
        if let index = selectedItemIDs.firstIndex(of: item.id) {
            selectedItemIDs.remove(at: index)
        } else {
            selectedItemIDs.append(item.id)
        }
    }

    private func delete(_ item: ClipboardHistoryItem) {
        selectedItemIDs.removeAll { $0 == item.id }
        store.delete(item)
    }

    private func move(_ item: ClipboardHistoryItem) {
        guard item.kind == .file || item.kind == .folder, pendingPasteItemID == nil else { return }
        pendingPasteItemID = item.id

        store.copy(item, using: clipboardManager)
        panel?.orderOut(nil)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            SelectionManager.pasteClipboardAsMove(into: pasteTargetProcessIdentifier)
            store.markUsed(item)
            pendingPasteItemID = nil
        }
    }

    private func translate(_ item: ClipboardHistoryItem) {
        guard let text = item.text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty
        else {
            return
        }

        store.markUsed(item)
        ClipboardPanel.onRequestTranslation?(text)
        ClipboardPanel.translationRequests.send(text)
    }

    private func search(_ item: ClipboardHistoryItem) {
        store.markUsed(item)

        if item.kind == .text {
            guard let text = item.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty
            else {
                return
            }
            openSearch(for: text)
            panel?.orderOut(nil)
            return
        }

        guard item.kind == .file || item.kind == .folder else {
            return
        }

        guard let filePath = item.filePath else {
            NSSound.beep()
            return
        }

        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: filePath)])
    }

    private func runOCR(for item: ClipboardHistoryItem) {
        guard activeOCRItemID == nil, item.kind == .image else { return }
        guard let image = store.image(for: item) else {
            NSSound.beep()
            return
        }
        activeOCRItemID = item.id

        Task {
            let recognizedText = await (try? OCRManager.recognizeText(in: image))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            await MainActor.run {
                activeOCRItemID = nil
                if !recognizedText.isEmpty {
                    clipboardManager.writeToClipboard(recognizedText)
                    store.addOCRText(recognizedText)
                } else {
                    NSSound.beep()
                }
            }
        }
    }

    private func preview(_ item: ClipboardHistoryItem) {
        guard let clipboardPanel = panel as? ClipboardPanel else {
            return
        }

        let presenter = ClipboardPreviewPresenter.shared
        if !presenter.isShowing {
            clipboardPanel.suspendDismissalForPreview()
        }

        let onClose: () -> Void = { [weak clipboardPanel] in
            clipboardPanel?.resumeDismissalAfterPreview()
        }

        if item.kind == .image, let image = store.image(for: item) {
            presenter.show(image: image, title: item.preview, owner: clipboardPanel, onClose: onClose)
        } else {
            presenter.show(text: item.text ?? item.preview, owner: clipboardPanel, onClose: onClose)
        }
    }

    private func openSearch(for text: String) {
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.google.com/search?q=\(encoded)")
        else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
