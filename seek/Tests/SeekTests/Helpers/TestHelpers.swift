import Foundation

enum TestHelpers {
    /// Polls `condition` on the main run loop until it is true or `timeout` elapses. Use instead of fixed sleeps.
    @discardableResult
    @MainActor
    static func waitUntil(timeout: TimeInterval = 3.0, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        return condition()
    }

    /// Async variant for tests that await tasks: yields until `condition` holds or `timeout` elapses.
    @discardableResult
    static func eventually(timeout: TimeInterval = 3.0, _ condition: @Sendable () async -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await condition() {
                return true
            }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return await condition()
    }
}
