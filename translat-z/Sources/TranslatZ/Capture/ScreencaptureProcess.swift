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

    // Stored closure; forwarded to process.terminationHandler on run().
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
        process.isRunning
    }

    init(arguments: [String]) {
        process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = arguments
    }

    func run() throws {
        lock.lock()
        let handler = _terminationHandler
        lock.unlock()
        process.terminationHandler = { p in
            handler?(p.terminationStatus)
        }
        try process.run()
    }

    func terminate() {
        guard process.isRunning else { return }
        process.terminate()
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
