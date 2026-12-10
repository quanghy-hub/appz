import AppKit
import AppzUI
import TapMouseCore
import UniformTypeIdentifiers

@MainActor
final class ActionPickerWindowController: NSWindowController, NSWindowDelegate {
    private let contentController: ActionPickerContentController

    var onCancel: (@MainActor () -> Void)? {
        get { contentController.onCancel }
        set { contentController.onCancel = newValue }
    }

    init(
        scheduler: any Scheduler = MainQueueScheduler.shared,
        onCancel: (@MainActor () -> Void)? = nil,
        completion: @escaping @MainActor (UserAction?) -> Void
    ) {
        contentController = ActionPickerContentController(
            scheduler: scheduler,
            onCancel: onCancel,
            completion: completion
        )
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: AppzPanelMetrics.utilityPanelWidth, height: AppzPanelMetrics.utilityPanelHeight),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Chọn hành động"
        window.contentViewController = contentController
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        contentController.closeWindow = { [weak window] in
            window?.close()
        }
        window.center()
    }

    func cancel() {
        contentController.cancel()
    }

    func windowWillClose(_: Notification) {
        contentController.handleWindowClose()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
