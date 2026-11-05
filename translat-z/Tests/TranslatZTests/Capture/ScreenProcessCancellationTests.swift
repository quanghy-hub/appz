import Foundation
@testable import TranslatZ
import XCTest

final class ScreenProcessCancellationTests: XCTestCase {
    final class MockProcessRunner: ScreenRecordingProcessRunning, @unchecked Sendable {
        private let lock = NSLock()
        private var _isCancelled = false
        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return _isCancelled
        }

        func run(arguments _: [String]) async -> Int32 {
            await withTaskCancellationHandler {
                // Sleep for up to 1 second unless cancelled
                for _ in 0 ..< 10 {
                    if Task.isCancelled {
                        break
                    }
                    try? await Task.sleep(nanoseconds: 20_000_000)
                }
                return 0
            } onCancel: {
                self.lock.lock()
                self._isCancelled = true
                self.lock.unlock()
            }
        }
    }

    @MainActor
    func testScreenRecordingServiceCancellationStopsProcess() async {
        let runner = MockProcessRunner()
        let settings = ScreenRecordingSettings(defaults: isolatedDefaults())
        let service = ScreenRecordingService(runner: runner)

        let task = Task {
            await service.startRecording(settings: settings)
        }

        // Cancel task almost immediately
        try? await Task.sleep(nanoseconds: 10_000_000)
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
