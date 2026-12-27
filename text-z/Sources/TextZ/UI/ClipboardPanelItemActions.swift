import AppKit
import AppzClipboard
import os.log

extension ClipboardPanelView {
    func paste(
        _ item: ClipboardHistoryItem,
        delayExecution: (@escaping () -> Void) -> Void = { block in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: block)
        },
        pasteClipboard: ((pid_t?) -> Void)? = nil
    ) {
        guard state.pendingPasteItemID == nil else { return }
        state.pendingPasteItemID = item.id

        store.copy(item, using: clipboardManager)
        panel?.orderOut(nil)

        delayExecution {
            if let pasteClipboard {
                pasteClipboard(pasteTargetProcessIdentifier)
            } else {
                SelectionManager.pasteClipboard(into: pasteTargetProcessIdentifier)
            }
            store.markUsed(item)
            state.pendingPasteItemID = nil
        }
    }

    /// Dán text thuần của item (bỏ định dạng); item không có text thì dán như thường.
    func pastePlain(
        _ item: ClipboardHistoryItem,
        delayExecution: (@escaping () -> Void) -> Void = { block in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: block)
        },
        pasteClipboard: ((pid_t?) -> Void)? = nil
    ) {
        guard let text = item.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            paste(item, delayExecution: delayExecution, pasteClipboard: pasteClipboard)
            return
        }
        guard state.pendingPasteItemID == nil else { return }
        state.pendingPasteItemID = item.id

        clipboardManager.writeToClipboard(text)
        panel?.orderOut(nil)

        delayExecution {
            if let pasteClipboard {
                pasteClipboard(pasteTargetProcessIdentifier)
            } else {
                SelectionManager.pasteClipboard(into: pasteTargetProcessIdentifier)
            }
            store.markUsed(item)
            state.pendingPasteItemID = nil
        }
    }

    /// ⌘C: copy item đang focus vào clipboard nhưng giữ panel mở.
    func copyFocused(_ item: ClipboardHistoryItem) {
        store.copy(item, using: clipboardManager)
    }

    func toggleSelection(for item: ClipboardHistoryItem) {
        state.toggleSelection(id: item.id)
    }

    func delete(_ item: ClipboardHistoryItem) {
        state.selectedItemIDs.removeAll { $0 == item.id }
        store.delete(item)
    }

    func move(
        _ item: ClipboardHistoryItem,
        delayExecution: (@escaping () -> Void) -> Void = { block in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: block)
        },
        pasteMove: ((pid_t?) -> Void)? = nil
    ) {
        guard item.kind == .file || item.kind == .folder, state.pendingPasteItemID == nil else { return }
        state.pendingPasteItemID = item.id

        store.copy(item, using: clipboardManager)
        panel?.orderOut(nil)

        delayExecution {
            if let pasteMove {
                pasteMove(pasteTargetProcessIdentifier)
            } else {
                SelectionManager.pasteClipboardAsMove(into: pasteTargetProcessIdentifier)
            }
            store.markUsed(item)
            state.pendingPasteItemID = nil
        }
    }

    func translate(_ item: ClipboardHistoryItem) {
        guard let text = item.text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty
        else {
            return
        }

        store.markUsed(item)
        ClipboardPanel.onRequestTranslation?(text)
    }

    func search(
        _ item: ClipboardHistoryItem,
        opener: ((URL) -> Bool)? = nil,
        fileViewer: (([URL]) -> Void)? = nil
    ) {
        store.markUsed(item)

        if item.kind == .text {
            guard let text = item.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty
            else {
                return
            }
            if let link = SearchURLBuilder.webURL(for: text) {
                if let opener {
                    _ = opener(link)
                } else {
                    NSWorkspace.shared.open(link)
                }
                panel?.orderOut(nil)
                return
            }
            if let opener {
                _ = openSearch(for: text, opener: opener)
            } else {
                openSearch(for: text)
            }
            panel?.orderOut(nil)
            return
        }

        guard item.kind == .file || item.kind == .folder else { return }

        guard let filePath = item.filePath else {
            NSSound.beep()
            return
        }

        if let fileViewer {
            fileViewer([URL(fileURLWithPath: filePath)])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: filePath)])
        }
    }

    func runOCR(
        for item: ClipboardHistoryItem,
        recognizer: (@Sendable (NSImage) async -> String?)? = nil
    ) {
        guard state.activeOCRItemID == nil, item.kind == .image else { return }
        guard let image = store.image(for: item) else {
            NSSound.beep()
            return
        }
        state.activeOCRItemID = item.id

        Task {
            let recognizedText: String
            if let recognizer {
                recognizedText = await recognizer(image)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            } else {
                do {
                    recognizedText = try await OCRManager.recognizeText(in: image)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                } catch {
                    os_log(.error, log: clipboardLog, "OCR recognition failed: %{public}@", error.localizedDescription)
                    recognizedText = ""
                }
            }

            await MainActor.run {
                state.activeOCRItemID = nil
                if !recognizedText.isEmpty {
                    clipboardManager.writeToClipboard(recognizedText)
                    if appSettings.enableClipboardHistory {
                        store.addOCRText(recognizedText)
                    }
                } else {
                    NSSound.beep()
                }
            }
        }
    }

    func preview(_ item: ClipboardHistoryItem, presenter: ClipboardPreviewPresenter = .shared) {
        guard let clipboardPanel = panel as? ClipboardPanel else { return }

        // One suspend per show: presenter.show() runs the previous onClose (one resume) before installing this one,
        // so switching previews never leaves the panel dismissable while a preview is still visible.
        clipboardPanel.suspendDismissalForPreview()

        let onClose: () -> Void = { [weak clipboardPanel] in
            clipboardPanel?.resumeDismissalAfterPreview()
        }

        if item.kind == .image, let image = store.image(for: item) {
            presenter.show(image: image, title: item.preview, owner: clipboardPanel, onClose: onClose)
        } else {
            presenter.show(text: item.text ?? item.preview, owner: clipboardPanel, onClose: onClose)
        }
    }

    @discardableResult
    func openSearch(for text: String, opener: (URL) -> Bool = { NSWorkspace.shared.open($0) }) -> Bool {
        guard let url = SearchURLBuilder.googleSearchURL(for: text) else {
            return false
        }
        return opener(url)
    }
}
