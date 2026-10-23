import AppKit
import TapMouseCore

private func appLog(_ message: String) {
    NSLog("[TapMouse] %@", message)
    fputs("[TapMouse] \(message)\n", stderr)
    TapMouseFileLog.shared.write(message)
}

@MainActor
final class AccessibilityMonitor {
    private var accessibilityRetryTimer: Timer?
    var onAccessibilityTrusted: (() -> Void)?

    func scheduleAccessibilityStatusRechecks(isPaused: Bool) {
        for delay in [2.0, 10.0, 30.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                let trusted = AXIsProcessTrusted()
                appLog("Accessibility status recheck after \(Int(delay))s: accessibilityTrusted=\(trusted ? 1 : 0)")
                if trusted {
                    self?.onAccessibilityTrusted?()
                    self?.stopAccessibilityRetryTimer()
                } else {
                    self?.startAccessibilityRetryTimerIfNeeded(isPaused: isPaused)
                }
            }
        }
    }

    func startAccessibilityRetryTimerIfNeeded(isPaused: Bool) {
        guard !isPaused else {
            return
        }
        guard accessibilityRetryTimer == nil else {
            return
        }
        guard !AXIsProcessTrusted() else {
            onAccessibilityTrusted?()
            return
        }

        accessibilityRetryTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                let trusted = AXIsProcessTrusted()
                appLog("Accessibility retry: accessibilityTrusted=\(trusted ? 1 : 0)")
                guard trusted else {
                    return
                }
                self?.onAccessibilityTrusted?()
                self?.stopAccessibilityRetryTimer()
            }
        }
    }

    func stopAccessibilityRetryTimer() {
        accessibilityRetryTimer?.invalidate()
        accessibilityRetryTimer = nil
    }
}
