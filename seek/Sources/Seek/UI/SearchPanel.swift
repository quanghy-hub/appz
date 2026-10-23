import AppKit
import AppzUI

final class SearchPanel: AppzFloatingPanel {
    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 56),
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

    override func resignKey() {
        super.resignKey()
        if isVisible {
            dismiss()
        }
    }
}
