import AppKit
import AppzUI

final class SearchPanel: AppzFloatingPanel {
    /// Delay before a lost key window dismisses the panel: an IME candidate window takes
    /// the key for a moment and must not close the panel.
    static let resignDismissDelay: TimeInterval = 0.08

    private var dismissWorkItem: DispatchWorkItem?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: PanelGeometry.maxPanelWidth, height: PanelGeometry.headerHeight),
            enableOutsideClickDismiss: false
        )
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        false
    }

    override func becomeKey() {
        super.becomeKey()
        cancelPendingDismiss()
    }

    override func resignKey() {
        super.resignKey()
        scheduleDismissIfStillInactive()
    }

    override func dismiss() {
        cancelPendingDismiss()
        super.dismiss()
    }

    /// Whether a resign should close the panel, re-checked after the debounce delay.
    static func shouldDismissAfterResign(isVisible: Bool, isKeyWindow: Bool) -> Bool {
        isVisible && !isKeyWindow
    }

    private func scheduleDismissIfStillInactive() {
        cancelPendingDismiss()
        guard isVisible else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            dismissWorkItem = nil
            guard Self.shouldDismissAfterResign(isVisible: isVisible, isKeyWindow: isKeyWindow) else {
                return
            }
            dismiss()
        }
        dismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.resignDismissDelay, execute: item)
    }

    private func cancelPendingDismiss() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
    }
}
