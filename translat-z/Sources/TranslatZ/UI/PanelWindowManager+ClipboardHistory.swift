import AppKit
import AppzClipboard

extension PanelWindowManager {
    public func showClipboardHistoryPanel(
        store: ClipboardHistoryStore,
        clipboardManager: ClipboardManager,
        pasteTargetProcessIdentifier: pid_t?
    ) {
        guard let action = clipboardPanelToggleState.beginToggle(
            isVisible: clipboardPanel?.isVisible == true
        ) else {
            return
        }

        defer {
            DispatchQueue.main.async { [weak self] in
                self?.clipboardPanelToggleState.finish()
            }
        }

        if action == .hide {
            clipboardPanel?.orderOut(nil)
            return
        }

        actionPanel?.orderOut(nil)

        if let settingsWindow, settingsWindow.isVisible {
            settingsWindow.orderOut(nil)
        }

        let panelFrame = clipboardPanelFrameNearMouse()
        let panel = clipboardPanel ?? ClipboardPanel(
            contentRect: panelFrame,
            store: store,
            clipboardManager: clipboardManager,
            appSettings: appSettings,
            pasteTargetProcessIdentifier: pasteTargetProcessIdentifier
        )
        panel.updatePasteTargetProcessIdentifier(pasteTargetProcessIdentifier)
        clipboardPanel = panel

        panel.setFrame(panelFrame, display: true)
        panel.makeKeyAndOrderFront(nil)
        panel.startOutsideClickDismissal()
    }

    private func clipboardPanelFrameNearMouse() -> NSRect {
        let savedWidth = UserDefaults.standard.double(forKey: "clipboardPanelWidth")
        let savedHeight = UserDefaults.standard.double(forKey: "clipboardPanelHeight")
        let width = savedWidth > 0 ? CGFloat(savedWidth) : UIConstants.Panel.clipboardDefaultWidth
        let height = savedHeight > 0 ? CGFloat(savedHeight) : UIConstants.Panel.clipboardDefaultHeight

        return panelFrameNearMouse(
            size: NSSize(width: width, height: height),
            xOffset: 10,
            yOffset: 10
        )
    }
}
