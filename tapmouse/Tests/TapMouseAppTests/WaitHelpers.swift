import Foundation

/// Poll `condition` on the main run loop in tiny steps until it returns `true` or the timeout
/// expires.  Returns `true` if the condition was satisfied, `false` on timeout.
///
/// - Parameters:
///   - timeout: Maximum wall-clock seconds to wait (default 2.0 s).
///   - condition: Closure evaluated after each pump; must be safe to call on the main thread.
@discardableResult
func waitUntil(timeout: TimeInterval = 2.0, _ condition: () -> Bool) -> Bool {
    let deadline = Date(timeIntervalSinceNow: timeout)
    while Date() < deadline {
        if condition() {
            return true
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
    }
    return condition()
}
