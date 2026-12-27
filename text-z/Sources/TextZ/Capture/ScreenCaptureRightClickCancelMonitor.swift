import AppKit
import CoreGraphics

/// Monitors for a right-click to cancel an in-progress screencapture session.
///
/// `NSEvent.addGlobalMonitorForEvents` sits above the CGEvent tap layer, so it
/// never fires when a tool like TapMouse suppresses `rightMouseDown` events
/// before they reach NSEvent. We work around this by polling
/// `CGEventSource.buttonState` on a tight timer, which reads the physical HID
/// state directly and is not affected by any event tap.
///
/// In addition, trackpad two-finger clicks may arrive via `NSEvent` global
/// monitor, so we monitor both.
@MainActor
final class ScreenCaptureRightClickCancelMonitor {
    private let cancelCapture: () -> Void
    private let pollingInterval: TimeInterval
    private let hidButtonState: (CGEventSourceStateID, CGMouseButton) -> Bool
    private let globalEventMonitorInstaller: (NSEvent.EventTypeMask, @escaping (NSEvent) -> Void) -> Any?
    private nonisolated(unsafe) let globalEventMonitorRemover: (Any) -> Void
    private let timerScheduler: ((TimeInterval, @escaping () -> Void) -> (() -> Void))?

    private(set) var isRunning: Bool = false
    private nonisolated(unsafe) var globalMonitorToken: Any?
    private nonisolated(unsafe) var timer: Timer?
    private var timerCanceller: (() -> Void)?

    init(
        cancelCapture: @escaping () -> Void,
        pollingInterval: TimeInterval = 0.05,
        hidButtonState: @escaping (CGEventSourceStateID, CGMouseButton) -> Bool = { CGEventSource.buttonState($0, button: $1) },
        globalEventMonitorInstaller: @escaping (NSEvent.EventTypeMask, @escaping (NSEvent) -> Void) -> Any? = { mask, handler in
            NSEvent.addGlobalMonitorForEvents(matching: mask, handler: handler)
        },
        globalEventMonitorRemover: @escaping (Any) -> Void = { token in
            NSEvent.removeMonitor(token)
        },
        timerScheduler: ((TimeInterval, @escaping () -> Void) -> (() -> Void))? = nil
    ) {
        self.cancelCapture = cancelCapture
        self.pollingInterval = pollingInterval
        self.hidButtonState = hidButtonState
        self.globalEventMonitorInstaller = globalEventMonitorInstaller
        self.globalEventMonitorRemover = globalEventMonitorRemover
        self.timerScheduler = timerScheduler
    }

    deinit {
        timer?.invalidate()
        if let globalMonitorToken {
            globalEventMonitorRemover(globalMonitorToken)
        }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true

        globalMonitorToken = globalEventMonitorInstaller([.rightMouseDown]) { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.triggerCancel()
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.triggerCancel()
                }
            }
        }

        if let timerScheduler {
            timerCanceller = timerScheduler(pollingInterval) { [weak self] in
                guard let self, isRunning else { return }
                if hidButtonState(.hidSystemState, .right) {
                    triggerCancel()
                }
            }
        } else {
            let newTimer = Timer(timeInterval: pollingInterval, repeats: true) { [weak self] _ in
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        guard let self, self.isRunning else { return }
                        if self.hidButtonState(.hidSystemState, .right) {
                            self.triggerCancel()
                        }
                    }
                } else {
                    Task { @MainActor [weak self] in
                        guard let self, isRunning else { return }
                        if hidButtonState(.hidSystemState, .right) {
                            triggerCancel()
                        }
                    }
                }
            }
            RunLoop.main.add(newTimer, forMode: .common)
            timer = newTimer
            timerCanceller = { [weak newTimer] in
                newTimer?.invalidate()
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false

        timerCanceller?()
        timerCanceller = nil
        timer?.invalidate()
        timer = nil

        if let token = globalMonitorToken {
            globalEventMonitorRemover(token)
            globalMonitorToken = nil
        }
    }

    private func triggerCancel() {
        guard isRunning else { return }
        stop()
        cancelCapture()
    }
}
