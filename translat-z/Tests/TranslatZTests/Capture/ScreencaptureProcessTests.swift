import AppKit
import os.lock
import XCTest

// MARK: - Fake process handle

/// A fake `ScreencaptureProcessHandle` that never touches `/usr/sbin/screencapture`.
final class FakeScreencaptureProcess: ScreencaptureProcessHandle, @unchecked Sendable {
    /// All mutable state protected by os_unfair_lock via nonisolated helpers
    private var _lock = os_unfair_lock()

    // Configurable behaviour
    var exitStatus: Int32
    var shouldThrowOnRun: Bool
    var runDelay: UInt64 // nanoseconds to wait before firing the handler

    // Observability
    private var _runCallCount = 0
    var runCallCount: Int {
        withLock { _runCallCount }
    }

    private var _terminateCallCount = 0
    var terminateCallCount: Int {
        withLock { _terminateCallCount }
    }

    private var _isRunning = false
    var isRunning: Bool {
        withLock { _isRunning }
    }

    var terminationHandler: (@Sendable (Int32) -> Void)?

    init(exitStatus: Int32 = 0, shouldThrowOnRun: Bool = false, runDelay: UInt64 = 0) {
        self.exitStatus = exitStatus
        self.shouldThrowOnRun = shouldThrowOnRun
        self.runDelay = runDelay
    }

    private func withLock<T>(_ body: () -> T) -> T {
        os_unfair_lock_lock(&_lock)
        defer { os_unfair_lock_unlock(&_lock) }
        return body()
    }

    func run() throws {
        withLock { _runCallCount += 1 }

        if shouldThrowOnRun {
            struct FakeError: Error {}
            throw FakeError()
        }

        withLock { _isRunning = true }

        let delay = runDelay
        let handler = terminationHandler
        let status = exitStatus

        Task {
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay)
            }
            self.withLock { self._isRunning = false }
            handler?(status)
        }
    }

    func terminate() {
        withLock {
            _terminateCallCount += 1
            _isRunning = false
        }
        // Fire the handler with status 1 (terminated) if we were running
        terminationHandler?(1)
    }
}

// MARK: - Fake launcher

final class FakeLauncher: ScreencaptureProcessLaunching, @unchecked Sendable {
    private let lock = NSLock()
    private var _lastProcess: FakeScreencaptureProcess?
    var lastProcess: FakeScreencaptureProcess? {
        lock.lock(); defer { lock.unlock() }
        return _lastProcess
    }

    /// Factory closure so each test can configure the fake
    let makeProcessClosure: ([String]) -> FakeScreencaptureProcess

    init(makeProcessClosure: @escaping ([String]) -> FakeScreencaptureProcess = { _ in FakeScreencaptureProcess() }) {
        self.makeProcessClosure = makeProcessClosure
    }

    func makeProcess(arguments: [String]) -> ScreencaptureProcessHandle {
        let p = makeProcessClosure(arguments)
        lock.lock()
        _lastProcess = p
        lock.unlock()
        return p
    }
}

// MARK: - Fake monitor

@MainActor
final class FakeRightClickMonitor {
    private(set) var startCount = 0
    private(set) var stopCount = 0
    var isRunning: Bool {
        startCount > stopCount
    }

    func makeMonitor() -> ScreenCaptureRightClickCancelMonitor {
        // We use the injectable timerScheduler=nil path; we just want to track start/stop
        // by swapping internal state; use a noop timer scheduler.
        ScreenCaptureRightClickCancelMonitor(
            cancelCapture: {},
            pollingInterval: 100, // very long; won't fire in tests
            hidButtonState: { _, _ in false },
            globalEventMonitorInstaller: { _, _ in nil },
            globalEventMonitorRemover: { _ in },
            timerScheduler: { _, _ in {} } // noop scheduler
        )
    }
}

// MARK: - ScreenCaptureService via runScreencapture

final class ScreencaptureProcessTests: XCTestCase {
    // MARK: ScreenCaptureService.runScreencapture tests

    /// Normal exit 0: data returned and temp file removed.
    @MainActor
    func testExitZeroReturnsDataAndRemovesTempFile() async throws {
        let tempDir = makeTempDir()
        let tempURL = tempDir.appendingPathComponent("capture-\(UUID().uuidString).png")
        let pngData = try XCTUnwrap(makePNGData())
        try pngData.write(to: tempURL)

        let launcher = FakeLauncher { _ in FakeScreencaptureProcess(exitStatus: 0) }

        let result = await ScreenCaptureService.runScreencapture(
            arguments: [tempURL.path],
            temporaryURL: tempURL,
            launcher: launcher,
            monitorFactory: monitorFactory()
        )

        XCTAssertNotNil(result)
        XCTAssertEqual(result, pngData)
        // Temp file must be cleaned up
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempURL.path))
    }

    /// Non-zero exit -> nil returned; temp file removed.
    @MainActor
    func testNonZeroExitReturnsNil() async throws {
        let tempDir = makeTempDir()
        let tempURL = tempDir.appendingPathComponent("capture-\(UUID().uuidString).png")
        try Data([1]).write(to: tempURL)

        let launcher = FakeLauncher { _ in FakeScreencaptureProcess(exitStatus: 1) }

        let result = await ScreenCaptureService.runScreencapture(
            arguments: [tempURL.path],
            temporaryURL: tempURL,
            launcher: launcher,
            monitorFactory: monitorFactory()
        )

        XCTAssertNil(result)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempURL.path))
    }

    /// run() throws -> nil returned and monitor stopped.
    @MainActor
    func testRunThrowsReturnsNilAndStopsMonitor() async {
        let tempURL = makeTempDir().appendingPathComponent("capture-\(UUID().uuidString).png")
        let fake = FakeScreencaptureProcess(shouldThrowOnRun: true)
        let launcher = FakeLauncher { _ in fake }

        var monitorRef: ScreenCaptureRightClickCancelMonitor?
        let factory: ScreenCaptureMonitorFactory = { handler in
            let m = ScreenCaptureRightClickCancelMonitor(
                cancelCapture: handler,
                pollingInterval: 100,
                hidButtonState: { _, _ in false },
                globalEventMonitorInstaller: { _, _ in nil },
                globalEventMonitorRemover: { _ in },
                timerScheduler: { _, _ in {} }
            )
            monitorRef = m
            return m
        }

        let result = await ScreenCaptureService.runScreencapture(
            arguments: [tempURL.path],
            temporaryURL: tempURL,
            launcher: launcher,
            monitorFactory: factory
        )

        // Yield so any pending @MainActor tasks (monitor stop) can run
        await Task.yield()

        XCTAssertNil(result)
        XCTAssertFalse(monitorRef?.isRunning ?? true, "Monitor should be stopped after throw")
    }

    /// Task cancelled while running -> terminate() called once and the call returns.
    @MainActor
    func testTaskCancelledWhileRunningCallsTerminate() async {
        let tempURL = makeTempDir().appendingPathComponent("capture-\(UUID().uuidString).png")
        // Long delay so we can cancel before it completes
        let fake = FakeScreencaptureProcess(exitStatus: 0, runDelay: 2_000_000_000)
        let launcher = FakeLauncher { _ in fake }

        let task = Task {
            await ScreenCaptureService.runScreencapture(
                arguments: [tempURL.path],
                temporaryURL: tempURL,
                launcher: launcher,
                monitorFactory: self.monitorFactory()
            )
        }

        // Let the process start
        try? await Task.sleep(nanoseconds: 20_000_000)
        task.cancel()
        _ = await task.value

        XCTAssertGreaterThanOrEqual(fake.terminateCallCount, 1)
    }

    /// Task cancelled before run() is called -> terminationHandler not needed; call returns.
    @MainActor
    func testTaskCancelledBeforeStart() async {
        let tempURL = makeTempDir().appendingPathComponent("capture-\(UUID().uuidString).png")
        let fake = FakeScreencaptureProcess(exitStatus: 0, runDelay: 500_000_000)
        let launcher = FakeLauncher { _ in fake }

        let task = Task<Data?, Never> {
            await ScreenCaptureService.runScreencapture(
                arguments: [tempURL.path],
                temporaryURL: tempURL,
                launcher: launcher,
                monitorFactory: self.monitorFactory()
            )
        }

        task.cancel()
        let result = await task.value
        // Either nil (cancelled before data) or terminate was called
        _ = result // just ensure it completes
    }

    /// Right-click cancel -> terminate called on the process.
    @MainActor
    func testRightClickCancelCallsTerminate() async {
        let tempURL = makeTempDir().appendingPathComponent("capture-\(UUID().uuidString).png")
        let fake = FakeScreencaptureProcess(exitStatus: 0, runDelay: 2_000_000_000)
        let launcher = FakeLauncher { _ in fake }

        var capturedCancelHandler: (() -> Void)?
        let factory: ScreenCaptureMonitorFactory = { handler in
            capturedCancelHandler = handler
            return ScreenCaptureRightClickCancelMonitor(
                cancelCapture: handler,
                pollingInterval: 100,
                hidButtonState: { _, _ in false },
                globalEventMonitorInstaller: { _, _ in nil },
                globalEventMonitorRemover: { _ in },
                timerScheduler: { _, _ in {} }
            )
        }

        let task = Task {
            await ScreenCaptureService.runScreencapture(
                arguments: [tempURL.path],
                temporaryURL: tempURL,
                launcher: launcher,
                monitorFactory: factory
            )
        }

        // Wait for run() to be called
        try? await Task.sleep(nanoseconds: 30_000_000)
        // Simulate right-click cancel
        await MainActor.run {
            capturedCancelHandler?()
        }
        _ = await task.value

        XCTAssertGreaterThanOrEqual(fake.terminateCallCount, 1)
    }

    // MARK: ScreenRecordingService.runScreencapture tests

    /// Returns termination status (0).
    func testScreenRecordingRunScreencaptureReturnsExitStatus() async {
        let fake = FakeScreencaptureProcess(exitStatus: 0)
        let launcher = FakeLauncher { _ in fake }

        let status = await ScreenRecordingService.runScreencapture(arguments: ["-test"], launcher: launcher)

        XCTAssertEqual(status, 0)
    }

    /// Returns -1 when run() throws.
    func testScreenRecordingRunScreencaptureReturnsMinusOneOnThrow() async {
        let fake = FakeScreencaptureProcess(shouldThrowOnRun: true)
        let launcher = FakeLauncher { _ in fake }

        let status = await ScreenRecordingService.runScreencapture(arguments: ["-test"], launcher: launcher)

        XCTAssertEqual(status, -1)
    }

    /// Terminates the process when task is cancelled.
    func testScreenRecordingRunScreencaptureTerminatesOnCancel() async {
        let fake = FakeScreencaptureProcess(exitStatus: 0, runDelay: 2_000_000_000)
        let launcher = FakeLauncher { _ in fake }

        let task = Task {
            await ScreenRecordingService.runScreencapture(arguments: ["-test"], launcher: launcher)
        }

        try? await Task.sleep(nanoseconds: 20_000_000)
        task.cancel()
        _ = await task.value

        XCTAssertGreaterThanOrEqual(fake.terminateCallCount, 1)
    }

    // MARK: Helpers

    private func makeTempDir() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScreencaptureProcessTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @MainActor
    private func monitorFactory() -> ScreenCaptureMonitorFactory {
        { handler in
            ScreenCaptureRightClickCancelMonitor(
                cancelCapture: handler,
                pollingInterval: 100,
                hidButtonState: { _, _ in false },
                globalEventMonitorInstaller: { _, _ in nil },
                globalEventMonitorRemover: { _ in },
                timerScheduler: { _, _ in {} }
            )
        }
    }

    private func makePNGData() -> Data? {
        let image = NSImage(size: NSSize(width: 2, height: 2))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 2, height: 2).fill()
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff)
        else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }
}
