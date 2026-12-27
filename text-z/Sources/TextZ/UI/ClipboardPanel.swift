import AppKit
import AppzClipboard
import AppzUI
import SwiftUI

public final class ClipboardPanel: AppzPopupPanel {
    @MainActor public static var onRequestTranslation: ((String) -> Void)?

    private let outsideClickDismissalMonitor = PanelOutsideClickDismissalMonitor()
    private let store: ClipboardHistoryStore
    private let clipboardManager: ClipboardManager
    private let appSettings: AppSettings
    /// Kept on the panel so swapping `contentView` for a new paste target preserves in-flight state/guards.
    private let state = ClipboardPanelState()
    private(set) var pasteTargetProcessIdentifier: pid_t?
    private var dismissalSuspensionCount = 0

    var isDismissalSuspended: Bool {
        dismissalSuspensionCount > 0
    }

    public init(
        contentRect: NSRect,
        store: ClipboardHistoryStore,
        clipboardManager: ClipboardManager,
        appSettings: AppSettings,
        pasteTargetProcessIdentifier: pid_t?
    ) {
        self.store = store
        self.clipboardManager = clipboardManager
        self.appSettings = appSettings
        self.pasteTargetProcessIdentifier = pasteTargetProcessIdentifier

        super.init(contentRect: contentRect, resizable: true, movableByWindowBackground: true)
        minSize = NSSize(width: UIConstants.Panel.clipboardMinWidth, height: UIConstants.Panel.clipboardMinHeight)

        installContentView()
    }

    func updatePasteTargetProcessIdentifier(_ processIdentifier: pid_t?) {
        guard pasteTargetProcessIdentifier != processIdentifier else { return }

        pasteTargetProcessIdentifier = processIdentifier
        installContentView()
    }

    func startOutsideClickDismissal() {
        outsideClickDismissalMonitor.start(
            for: self,
            shouldDismiss: { [weak self] in self?.isDismissalSuspended != true },
            dismiss: { [weak self] in
                self?.orderOut(nil)
            }
        )
    }

    override public func resignKey() {
        super.resignKey()

        guard !isDismissalSuspended else {
            return
        }
        orderOut(nil)
    }

    override public func orderOut(_ sender: Any?) {
        outsideClickDismissalMonitor.stop()
        super.orderOut(sender)
    }

    func suspendDismissalForScreenCapture() {
        suspendDismissal()
    }

    func resumeDismissalAfterScreenCapture() {
        resumeDismissal()
    }

    func suspendDismissalForPreview() {
        suspendDismissal()
    }

    func resumeDismissalAfterPreview() {
        resumeDismissal()
    }

    private func suspendDismissal() {
        dismissalSuspensionCount += 1
    }

    private func resumeDismissal() {
        dismissalSuspensionCount = max(0, dismissalSuspensionCount - 1)
    }

    private func installContentView() {
        contentView = NSHostingView(
            rootView: ClipboardPanelView(
                store: store,
                clipboardManager: clipboardManager,
                appSettings: appSettings,
                pasteTargetProcessIdentifier: pasteTargetProcessIdentifier,
                panel: self,
                state: state
            )
        )
    }
}
