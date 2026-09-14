import AppKit
import MacMouseCore

private func appLog(_ message: String) {
    NSLog("[TapMouse] %@", message)
    fputs("[TapMouse] \(message)\n", stderr)
    TapMouseFileLog.shared.write(message)
}

@MainActor
final class AccessibilityMonitor {
    private var accessibilityRetryTimer: Timer?
    private let accessibilityReminderKey = "TapMouse.lastAccessibilityReminderDate"

    var onAccessibilityTrusted: (() -> Void)?

    func requestAccessibilityIfNeeded() {
        guard !AXIsProcessTrusted() else {
            appLog("Accessibility permission already trusted")
            return
        }

        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        let promptRequested = AXIsProcessTrustedWithOptions(options)
        appLog("Accessibility permission missing; requested macOS prompt, accessibilityTrusted=\(promptRequested ? 1 : 0)")
        startAccessibilityRetryTimerIfNeeded(isPaused: false)
        guard shouldLogAccessibilityReminder() else {
            return
        }
        appLog("Enable MacMouse in System Settings > Privacy & Security > Accessibility if shortcuts stop firing")
    }

    private func shouldLogAccessibilityReminder() -> Bool {
        let now = Date()
        let defaults = UserDefaults.standard
        if let lastReminder = defaults.object(forKey: accessibilityReminderKey) as? Date,
           now.timeIntervalSince(lastReminder) < 86400
        {
            return false
        }
        defaults.set(now, forKey: accessibilityReminderKey)
        return true
    }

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
