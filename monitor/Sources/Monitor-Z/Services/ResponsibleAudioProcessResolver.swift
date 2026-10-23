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

    static func ownerPID(for pid: pid_t) -> pid_t {
        guard let resolveOwner else { return pid }
        let owner = resolveOwner(pid)
        return owner > 0 ? owner : pid
    }

    static func displayName(for pid: pid_t, fallback: String) -> String {
        if let app = NSRunningApplication(processIdentifier: pid),
           let name = app.localizedName,
           !name.isEmpty
        {
            return name
        }

        // Use MAXCOMLEN (16) for short name, but allow larger buffer for full name
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        if proc_name(pid, &buffer, UInt32(buffer.count)) > 0 {
            let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
            if let name = String(bytes: bytes, encoding: .utf8), !name.isEmpty {
                return name
            }
        }

        return fallback
    }
}
