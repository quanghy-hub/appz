import AppKit

@MainActor
public final class PanelOutsideClickDismissalMonitor {
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var generation = 0

    public init() {}

    public func start(
        for panel: NSPanel,
        shouldDismiss: @escaping @MainActor () -> Bool = { true },
        dismiss: @escaping @MainActor () -> Void
    ) {
        stop()
        let token = generation

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self, weak panel] event in
            guard let self, self.generation == token, let panel else { return event }
            if event.window !== panel, event.window?.parent !== panel {
                guard shouldDismiss() else { return event }
                dismiss()
            }
            return event
        }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.generation == token, shouldDismiss() else { return }
                dismiss()
            }
        }
    }

    public func stop() {
        generation &+= 1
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
