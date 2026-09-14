import AppKit
import AppzUI
import SwiftUI

public class FlatPanel: NSPanel {
    private let outsideClickDismissalMonitor = PanelOutsideClickDismissalMonitor()

    public init(contentRect: NSRect, manager: TranslationManager, appSettings: AppSettings) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )

        level = .floating
        isMovableByWindowBackground = true
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false

        let hostingView = NSHostingView(rootView: FlatPanelView(manager: manager, appSettings: appSettings, panel: self))
        contentView = hostingView
    }

    /// Allow the panel to receive focus when the user clicks the input field.
    override public var canBecomeKey: Bool {
        true
    }

    func startOutsideClickDismissal() {
        outsideClickDismissalMonitor.start(for: self) { [weak self] in
            self?.orderOut(nil)
        }
    }

    override public func resignKey() {
        super.resignKey()
        orderOut(nil)
    }

    override public func orderOut(_ sender: Any?) {
        outsideClickDismissalMonitor.stop()
        super.orderOut(sender)
    }
}
