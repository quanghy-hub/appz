import AppKit
import AppzUI
import SwiftUI

public class FlatPanel: AppzPopupPanel {
    private let outsideClickDismissalMonitor = PanelOutsideClickDismissalMonitor()

    init(
        contentRect: NSRect,
        manager: TranslationManager,
        appSettings: AppSettings,
        permissionManager: PermissionManager = .shared,
        panelNotifier: TranslationPanelNotifier = .shared
    ) {
        super.init(contentRect: contentRect, resizable: true, movableByWindowBackground: true)

        let hostingView = NSHostingView(rootView: FlatPanelView(
            manager: manager,
            appSettings: appSettings,
            panel: self,
            permissionManager: permissionManager,
            panelNotifier: panelNotifier
        ))
        contentView = hostingView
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
        NotificationCenter.default.post(name: .flatPanelDidHide, object: self)
    }
}
