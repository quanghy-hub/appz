import Foundation
import XCTest

final class ScreenProcessCancellationTests: XCTestCase {
    final class MockProcessRunner: ScreenRecordingProcessRunning, @unchecked Sendable {
        private let lock = NSLock()
        private var _isCancelled = false
        private var _hasStarted = false
        private var cancelContinuation: CheckedContinuation<Int32, Never>?

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return _isCancelled
        }

        var hasStarted: Bool {
            lock.lock()
            defer { lock.unlock() }
            return _hasStarted
        }

        func run(arguments _: [String]) async -> Int32 {
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    lock.lock()
                    _hasStarted = true
                    if _isCancelled || Task.isCancelled {
                        lock.unlock()
                        continuation.resume(returning: 1)
                    } else {
                        cancelContinuation = continuation
                        lock.unlock()
                    }
                }
            } onCancel: {
                self.lock.lock()
                self._isCancelled = true
                let continuation = self.cancelContinuation
                self.cancelContinuation = nil
                self.lock.unlock()
                continuation?.resume(returning: 1)
            }
        }
    }

    @MainActor
    func testScreenRecordingServiceCancellationStopsProcess() async {
        let defaults = isolatedDefaults()
        let runner = MockProcessRunner()
        let settings = ScreenRecordingSettings(defaults: defaults)
        let service = ScreenRecordingService(runner: runner)

        let task = Task {
            await service.startRecording(settings: settings)
        }

        let started = await TestHelpers.eventually {
            runner.hasStarted
        }
        XCTAssertTrue(started, "Process runner should have started")

        task.cancel()
        _ = await task.value

        XCTAssertTrue(runner.isCancelled)
    }

    private func isolatedDefaults() -> UserDefaults {
        let suiteName = "TranslatZTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }
}
