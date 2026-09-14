import AppKit

@MainActor
final class ScreenCaptureRightClickCancellationMonitor {
    private var globalMonitor: Any?
    private let cancelCapture: () -> Void

    init(cancelCapture: @escaping () -> Void) {
        self.cancelCapture = cancelCapture
    }

    func start() {
        guard globalMonitor == nil else { return }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.cancelCapture()
            }
        }
    }

    func stop() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
    }
}
