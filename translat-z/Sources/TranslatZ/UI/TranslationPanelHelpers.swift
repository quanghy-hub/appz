import Foundation

@MainActor
final class TranslationPanelCopiedState {
    private(set) var isCopied: Bool = false
    private var resetTask: Task<Void, Never>?

    init(isCopied: Bool = false) {
        self.isCopied = isCopied
    }

    func markCopied(
        delay: TimeInterval = UIConstants.Timing.copiedReset,
        onStateChange: (@MainActor (Bool) -> Void)? = nil,
        customSleep: (@Sendable (UInt64) async throws -> Void)? = nil
    ) {
        resetTask?.cancel()
        isCopied = true
        onStateChange?(true)

        resetTask = Task { @MainActor [weak self] in
            let delayNs = UInt64(delay * 1_000_000_000)
            if let customSleep {
                try? await customSleep(delayNs)
            } else {
                try? await Task.sleep(nanoseconds: delayNs)
            }
            guard !Task.isCancelled else { return }
            self?.isCopied = false
            onStateChange?(false)
        }
    }

    func reset() {
        resetTask?.cancel()
        resetTask = nil
        isCopied = false
    }

    func cancel() {
        resetTask?.cancel()
        resetTask = nil
    }
}
