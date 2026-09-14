import AppKit

extension ClipboardPanelView {
    func pasteSelection() {
        guard pendingPasteItemID == nil else { return }

        let pairs = selectedItems.compactMap { item in
            store.content(for: item).map { (item, $0) }
        }
        guard let firstItem = pairs.first?.0 else {
            NSSound.beep()
            return
        }

        pendingPasteItemID = firstItem.id

        if shouldPasteSequentially(pairs) {
            pasteSequentially(pairs)
            return
        }

        clipboardManager.writeToClipboard(pairs.map(\.1))
        panel?.orderOut(nil)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            SelectionManager.pasteClipboard(into: pasteTargetProcessIdentifier)
            pairs.forEach { store.markUsed($0.0) }
            selectedItemIDs.removeAll()
            pendingPasteItemID = nil
        }
    }

    private func pasteSequentially(_ pairs: [(ClipboardHistoryItem, ClipboardContent)]) {
        panel?.orderOut(nil)

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 80_000_000)
            activatePasteTarget()
            try? await Task.sleep(nanoseconds: 180_000_000)

            for pair in pairs {
                clipboardManager.writeToClipboard(pair.1)
                try? await Task.sleep(nanoseconds: 90_000_000)
                KeyboardShortcutSimulator.paste()
                store.markUsed(pair.0)
                try? await Task.sleep(nanoseconds: 200_000_000)
            }

            selectedItemIDs.removeAll()
            pendingPasteItemID = nil
        }
    }

    private func activatePasteTarget() {
        guard let pasteTargetProcessIdentifier,
              let app = NSRunningApplication(processIdentifier: pasteTargetProcessIdentifier)
        else {
            return
        }

        if #available(macOS 14.0, *) {
            app.activate(options: [])
        } else {
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }

    private func shouldPasteSequentially(_ pairs: [(ClipboardHistoryItem, ClipboardContent)]) -> Bool {
        let contents = pairs.map(\.1)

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

        if contents.count == 1 {
            return false
        }

        return true
    }
}
