import AppzFoundation
import Carbon
import Foundation

private let inputGuardLogger = AppLogger.make(category: "InputSource")

/// Switches the keyboard input source to the ASCII (ABC) layout when the
/// search panel is shown and restores the previous source when it hides.
@MainActor
final class ASCIIInputGuard {
    // MARK: - Backend

    struct Backend: @unchecked Sendable {
        /// Returns the ID of the currently active keyboard input source.
        var currentID: () -> String?
        /// Returns the ID of the system's current ASCII-capable keyboard layout.
        var asciiID: () -> String?
        /// Selects the input source identified by `id`.
        var select: (String) -> Void

        // MARK: System backend

        static let system = Backend(
            currentID: {
                guard let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
                    return nil
                }
                return inputSourceID(src)
            },
            asciiID: {
                guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue() else {
                    return nil
                }
                return inputSourceID(src)
            },
            select: { id in
                let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
                guard
                    let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource],
                    let first = list.first
                else { return }
                TISSelectInputSource(first)
            }
        )

        // MARK: Helpers

        private static func inputSourceID(_ src: TISInputSource) -> String? {
            guard
                let ptr = TISGetInputSourceProperty(src, kTISPropertyInputSourceID)
            else { return nil }
            return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
        }
    }

    // MARK: - State

    private let backend: Backend
    /// The ID saved before we switched to ASCII, or `nil` if no switch was made.
    private var savedID: String?

    // MARK: - Init

    init(backend: Backend = .system) {
        self.backend = backend
    }

    // MARK: - Public API

    /// Switches to the ASCII layout, remembering the current source for `release()`.
    /// A second call before `release()` is a no-op (the saved ID is not overwritten with ABC).
    func engage() {
        guard let ascii = backend.asciiID() else { return }
        let current = backend.currentID() ?? ""

        // Already on ASCII — nothing to remember, nothing to switch.
        if current == ascii {
            return
        }

        // Only remember once; a double-engage must not overwrite the real source with ABC.
        if savedID == nil {
            savedID = current
        }
        backend.select(ascii)
        let now = backend.currentID() ?? "nil"
        inputGuardLogger.notice("engage: \(current, privacy: .public) -> \(ascii, privacy: .public), now \(now, privacy: .public)")
    }

    /// Re-asserts ABC if the input method switched back while we were engaged.
    func verifyEngaged() {
        guard savedID != nil, let ascii = backend.asciiID(), let current = backend.currentID() else { return }
        if current == ascii {
            inputGuardLogger.notice("verify: still \(ascii, privacy: .public)")
            return
        }
        inputGuardLogger.notice("verify: reverted to \(current, privacy: .public), reselecting \(ascii, privacy: .public)")
        backend.select(ascii)
        inputGuardLogger.notice("verify: now \(self.backend.currentID() ?? "nil", privacy: .public)")
    }

    /// Restores the input source that was active before `engage()`.
    /// Calling `release()` twice (or without a prior `engage()`) is a no-op.
    func release() {
        guard let id = savedID else { return }
        savedID = nil
        backend.select(id)
        inputGuardLogger.notice("release: restore \(id, privacy: .public)")
    }
}
