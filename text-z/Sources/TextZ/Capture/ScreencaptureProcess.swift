import Foundation

// MARK: - Protocols

/// A handle to a single screencapture process invocation.
public protocol ScreencaptureProcessHandle: AnyObject, Sendable {
    var isRunning: Bool { get }
    func run() throws
    func terminate()
    var terminationHandler: (@Sendable (Int32) -> Void)? { get set }
}

/// Creates `ScreencaptureProcessHandle` instances for given arguments.
public protocol ScreencaptureProcessLaunching: Sendable {
    func makeProcess(arguments: [String]) -> ScreencaptureProcessHandle
}

// MARK: - Production implementation

/// Wraps `Foundation.Process` to call `/usr/sbin/screencapture`.
final class LiveScreencaptureProcess: ScreencaptureProcessHandle, @unchecked Sendable {
    private let process: Process
    private let lock = NSLock()
    private var hasLaunched = false
    private var hasExited = false
    private var pendingTerminate = false

    // Stored closure; read dynamically inside process.terminationHandler.
    private var _terminationHandler: (@Sendable (Int32) -> Void)?
    var terminationHandler: (@Sendable (Int32) -> Void)? {
        get {
            lock.lock(); defer { lock.unlock() }
            return _terminationHandler
        }
        set {
            lock.lock(); defer { lock.unlock() }
            _terminationHandler = newValue
        }
    }

    var isRunning: Bool {
        lock.lock(); defer { lock.unlock() }
        return hasLaunched && !hasExited && process.isRunning
    }

    init(arguments: [String]) {
        process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = arguments
    }

    func run() throws {
        lock.lock()
        if pendingTerminate {
            hasExited = true
            let handler = _terminationHandler
            lock.unlock()
            handler?(-1)
            return
        }
        process.terminationHandler = { [weak self] proc in
            guard let self else { return }
            lock.lock()
            hasExited = true
            let handler = _terminationHandler
            lock.unlock()
            handler?(proc.terminationStatus)
        }
        do {
            try process.run()
            hasLaunched = true
            let shouldTerminate = pendingTerminate && process.isRunning
            lock.unlock()
            if shouldTerminate {
                process.terminate()
            }
        } catch {
            hasExited = true
            lock.unlock()
            throw error
        }
    }

    func terminate() {
        lock.lock()
        pendingTerminate = true
        let canTerminate = hasLaunched && !hasExited && process.isRunning
        lock.unlock()
        if canTerminate {
            process.terminate()
        }
    }
}

/// Thread-safe gate preventing `/usr/sbin/screencapture` launch after task cancellation.
final class ScreencaptureCancelGate: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var launched = false

    /// Marks the gate cancelled; returns `true` if the process was already launched and should be terminated.
    func cancel() -> Bool {
        lock.lock(); defer { lock.unlock() }
        cancelled = true
        return launched
    }

    /// Attempts to enter launch; returns `false` if already cancelled before launch.
    func beginLaunch() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !cancelled else { return false }
        launched = true
        return true
    }
}

/// Production launcher; use `ScreencaptureProcessLauncher.live` as the default.
public struct ScreencaptureProcessLauncher: ScreencaptureProcessLaunching {
    public static let live = ScreencaptureProcessLauncher()

    public init() {}

    public func makeProcess(arguments: [String]) -> ScreencaptureProcessHandle {
        LiveScreencaptureProcess(arguments: arguments)
    }
}
