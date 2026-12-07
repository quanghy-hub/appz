import AppKit
import AppzClipboard

extension ClipboardPanelView {
    func pasteSelection(
        pasteClipboard: ((pid_t?) -> Void)? = nil,
        delayExecution: (@escaping () -> Void) -> Void = { block in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: block)
        },
        sequentialPaster: (([(ClipboardHistoryItem, ClipboardContent)]) -> Void)? = nil
    ) {
        guard state.pendingPasteItemID == nil else { return }

        let pairs = ClipboardBatchPastePlan.orderedPairs(for: selectedItems) { item in
            store.content(for: item)
        }
        guard let firstItem = pairs.first?.0 else {
            NSSound.beep()
            return
        }

        state.pendingPasteItemID = firstItem.id

        if ClipboardBatchPastePlan.shouldPasteSequentially(pairs.map(\.1)) {
            if let sequentialPaster {
                sequentialPaster(pairs)
            } else {
                pasteSequentially(pairs)
            }
            return
        }

        clipboardManager.writeToClipboard(pairs.map(\.1))
        panel?.orderOut(nil)

        delayExecution {
            if let pasteClipboard {
                pasteClipboard(pasteTargetProcessIdentifier)
            } else {
                SelectionManager.pasteClipboard(into: pasteTargetProcessIdentifier)
            }
            pairs.forEach { store.markUsed($0.0) }
            state.selectedItemIDs.removeAll()
            state.pendingPasteItemID = nil
        }
    }

    func pasteSequentially(
        _ pairs: [(ClipboardHistoryItem, ClipboardContent)],
        pasteSimulator: (@MainActor () -> Void)? = nil,
        appActivator: (@MainActor (pid_t) -> Void)? = nil,
        sleepNanos: (@Sendable (UInt64) async -> Void)? = nil
    ) {
        panel?.orderOut(nil)

        Task { @MainActor in
            if let sleepNanos {
                await sleepNanos(UIConstants.Timing.sequentialPasteDelay)
            } else {
                try? await Task.sleep(nanoseconds: UIConstants.Timing.sequentialPasteDelay)
            }
            activatePasteTarget(appActivator: appActivator)
            if let sleepNanos {
                await sleepNanos(UIConstants.Timing.sequentialPasteGap)
            } else {
                try? await Task.sleep(nanoseconds: UIConstants.Timing.sequentialPasteGap)
            }

            for pair in pairs {
                clipboardManager.writeToClipboard(pair.1)
                if let sleepNanos {
                    await sleepNanos(90_000_000)
                } else {
                    try? await Task.sleep(nanoseconds: 90_000_000)
                }
                if let pasteSimulator {
                    pasteSimulator()
                } else {
                    KeyboardShortcutSimulator.paste()
                }
                store.markUsed(pair.0)
                if let sleepNanos {
                    await sleepNanos(200_000_000)
                } else {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
            }

            state.selectedItemIDs.removeAll()
            state.pendingPasteItemID = nil
        }
    }

    func activatePasteTarget(appActivator: (@MainActor (pid_t) -> Void)? = nil) {
        guard let pasteTargetProcessIdentifier else { return }

        if let appActivator {
            appActivator(pasteTargetProcessIdentifier)
            return
        }

        guard let app = NSRunningApplication(processIdentifier: pasteTargetProcessIdentifier) else {
            return
        }

        if #available(macOS 14.0, *) {
            app.activate(options: [])
        } else {
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }
}
