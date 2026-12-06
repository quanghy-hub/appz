import Foundation

/// A tiny main-thread debouncer used to coalesce folder scans while the user types.
@MainActor
final class SearchDebouncer {
    private let delay: Duration
    private var task: Task<Void, Never>?

    init(delay: Duration = .milliseconds(120)) {
        self.delay = delay
    }

    var isPending: Bool {
        task != nil
    }

    /// Schedules `action` after the delay, cancelling any still-pending invocation.
    func schedule(_ action: @escaping @MainActor () -> Void) {
        task?.cancel()
        task = Task { [delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            action()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}
