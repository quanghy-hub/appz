import Foundation

/// Hộp resume đúng một lần cho race startup/timeout: bên về trước thắng, bên còn lại no-op.
public final class OnceResumeBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?

    public init(_ continuation: CheckedContinuation<T, Never>? = nil) {
        self.continuation = continuation
    }

    public func store(_ continuation: CheckedContinuation<T, Never>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    public func resume(with value: T) {
        lock.lock()
        let continuation = continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: value)
    }
}

extension OnceResumeBox where T == Void {
    // Tương thích caller cũ (DictationController): `OnceResumeBox()` suy ra Void nhờ init này.
    public convenience init() {
        self.init(nil)
    }

    public func resume() {
        resume(with: ())
    }
}
