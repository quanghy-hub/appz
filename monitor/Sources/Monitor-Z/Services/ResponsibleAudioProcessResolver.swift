import AppKit
import Darwin

enum ResponsibleAudioProcessResolver {
    /// Private SPI to resolve the responsible app PID for an audio process.
    /// Falls back gracefully if the symbol is unavailable (e.g., macOS version change).
    private static let resolveOwner: (@convention(c) (pid_t) -> pid_t)? = {
        guard let symbol = dlsym(
            UnsafeMutableRawPointer(bitPattern: -2),
            "responsibility_get_pid_responsible_for_pid"
        ) else {
            logger.info("ResponsibleAudioProcessResolver: private SPI not available, using direct PID")
            return nil
        }
        return unsafeBitCast(symbol, to: (@convention(c) (pid_t) -> pid_t).self)
    }()

    /// Returns the responsible PID for `pid`, or `pid` itself when:
    /// - the SPI is unavailable,
    /// - `pid` itself is non-positive (invalid),
    /// - the SPI returns a non-positive value (error), or
    /// - the SPI returns the same PID (no remapping needed).
    static func ownerPID(for pid: pid_t) -> pid_t {
        guard let resolveOwner, pid > 0 else { return pid }
        let owner = resolveOwner(pid)
        // A5: treat non-positive result as "no responsible process"
        guard owner > 0 else { return pid }
        return owner
    }

    /// Returns a human-readable display name for the process identified by `pid`.
    ///
    /// Runs on the main actor: `NSRunningApplication` is AppKit state and must not be touched from a
    /// background executor. The POSIX `proc_name` fallback is actor-agnostic. `AudioSessionCatalog` calls
    /// this inside `MainActor.run`.
    @MainActor
    static func displayName(for pid: pid_t, fallback: String) -> String {
        if let app = NSRunningApplication(processIdentifier: pid),
           let name = app.localizedName,
           !name.isEmpty
        {
            return name
        }

        return processName(for: pid) ?? fallback
    }

    /// POSIX process name lookup; safe to call from any actor.
    private static func processName(for pid: pid_t) -> String? {
        // Use MAXPATHLEN-sized buffer to capture longer process names
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        guard let name = String(bytes: bytes, encoding: .utf8), !name.isEmpty else { return nil }
        return name
    }
}
