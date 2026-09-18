import AppKit
import CoreGraphics

/// Monitors for a right-click to cancel an in-progress screencapture session.
///
/// `NSEvent.addGlobalMonitorForEvents` sits above the CGEvent tap layer, so it
/// never fires when a tool like TapMouse suppresses `rightMouseDown` events
/// before they reach NSEvent.  We work around this by polling
/// `CGEventSource.buttonState` on a tight timer, which reads the physical HID
/// state directly and is not affected by any event tap.
@MainActor
final class ScreenCaptureRightClickCancellationMonitor {
    private var timer: Timer?
    private let cancelCapture: () -> Void

    init(cancelCapture: @escaping () -> Void) {
        self.cancelCapture = cancelCapture
    }

    func start() {
        guard timer == nil else { return }

        // Poll every 50 ms — fast enough to feel instant, cheap enough to be safe.
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard CGEventSource.buttonState(.hidSystemState, button: .right) else { return }
            Task { @MainActor [weak self] in
                self?.cancelCapture()
                self?.stop()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}
