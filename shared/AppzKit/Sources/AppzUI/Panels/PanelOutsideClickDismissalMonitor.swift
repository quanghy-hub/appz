import AppKit

@MainActor
public final class PanelOutsideClickDismissalMonitor {
    private var localMonitor: Any?
    private var globalMonitor: Any?

    public init() {}

    public func start(
        for panel: NSPanel,
        shouldDismiss: @escaping @MainActor () -> Bool = { true },
        dismiss: @escaping @MainActor () -> Void
    ) {
        stop()

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak panel] event in
            guard let panel else { return event }
            if event.window !== panel, event.window?.parent !== panel {
                guard shouldDismiss() else { return event }
                dismiss()
            }
            return event
        }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
            DispatchQueue.main.async {
                guard shouldDismiss() else { return }
                dismiss()
            }
        }
    }

    public func stop() {
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
    }

}
