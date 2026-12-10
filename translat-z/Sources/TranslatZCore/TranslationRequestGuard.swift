import Foundation

@MainActor
public final class TranslationRequestGuard {
    public private(set) var currentRequestID: Int = 0

    public init(initialRequestID: Int = 0) {
        currentRequestID = initialRequestID
    }

    @discardableResult
    public func nextRequestID() -> Int {
        currentRequestID += 1
        return currentRequestID
    }

    public func isValid(requestID: Int, isCancelled: Bool = false) -> Bool {
        !isCancelled && requestID == currentRequestID
    }

    public func invalidate() {
        currentRequestID += 1
    }
}
