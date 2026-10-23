import AppKit
import TapMouseCore
import UniformTypeIdentifiers

@MainActor
final class ActionPickerWindowController: NSWindowController {
    private let contentController: ActionPickerContentController

    init(completion: @escaping @MainActor (UserAction?) -> Void) {
        contentController = ActionPickerContentController(completion: completion)
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 540),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Choose Action"
        window.contentViewController = contentController
        window.isReleasedWhenClosed = false
        super.init(window: window)
        contentController.closeWindow = { [weak window] in
            window?.close()
        }
        window.center()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
