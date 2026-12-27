import Foundation
import XCTest

/// Additional flow tests for ScreenRecordingService covering paths not in existing tests:
/// - alreadyRecording guard
/// - invalidOutputDirectory (unwritable path)
/// - status == -1 -> .failed
/// - status 0 + missing file -> .failed (file not created by runner)
/// - recordingInProgress resets after every outcome
/// - unique file naming when candidate name collides
/// - screencaptureArguments static helper
final class ScreenRecordingServiceFlowTests: XCTestCase {
    // MARK: - alreadyRecording

    @MainActor
    func testAlreadyRecordingReturnedWhenSecondConcurrentCallMade() async {
        let directory = temporaryDirectory()
        let settings = makeSettings(directory: directory)

        // Block the first call until the second returns
        let firstStarted = expectation(description: "first recording started")
        let continueFirst = expectation(description: "continue first")

        let service = ScreenRecordingService(
            processRunner: { _ in
                firstStarted.fulfill()
                await self.fulfillment(of: [continueFirst], timeout: 2.0)
                return 1
            },
            dateProvider: { Date(timeIntervalSince1970: 1_700_000_000) }
        )

        async let firstResult = service.startRecording(settings: settings)
        await fulfillment(of: [firstStarted], timeout: 2.0)

        let secondResult = await service.startRecording(settings: settings)
        XCTAssertEqual(secondResult, .alreadyRecording)

        continueFirst.fulfill()
        let first = await firstResult
        XCTAssertEqual(first, .cancelled)
    }

    // MARK: - permission preflight

    @MainActor
    func testPermissionDeniedReturnsDeniedAndDoesNotRunProcess() async {
        let directory = temporaryDirectory()
        let settings = makeSettings(directory: directory)
        var callCount = 0
        let service = ScreenRecordingService(
            processRunner: { _ in
                callCount += 1
                return 0
            },
            permissionChecker: { false },
            dateProvider: { Date(timeIntervalSince1970: 1_700_000_000) }
        )

        let result = await service.startRecording(settings: settings)

        XCTAssertEqual(result, .permissionDenied)
        XCTAssertEqual(callCount, 0)
    }

    // MARK: - recordingInProgress resets after each outcome

    @MainActor
    func testRecordingInProgressResetsAfterSaved() async {
        let directory = temporaryDirectory()
        let settings = makeSettings(directory: directory)
        var callCount = 0
        let service = ScreenRecordingService(
            processRunner: { args in
                callCount += 1
                try? Data([1]).write(to: URL(fileURLWithPath: args.last!))
                return 0
            },
            dateProvider: { Date(timeIntervalSince1970: Double(callCount) * 1_700_000_000) }
        )

        let r1 = await service.startRecording(settings: settings)
        guard case .saved = r1 else { XCTFail("Expected saved, got \(r1)"); return }

        // Should be able to start again
        let r2 = await service.startRecording(settings: settings)
        guard case .saved = r2 else { XCTFail("Expected saved on second call, got \(r2)"); return }
        XCTAssertNotEqual(r1, r2, "Second recording should produce a different URL")
    }

    @MainActor
    func testRecordingInProgressResetsAfterCancelled() async {
        let directory = temporaryDirectory()
        let settings = makeSettings(directory: directory)
        let service = ScreenRecordingService(
            processRunner: { _ in 1 },
            dateProvider: { Date(timeIntervalSince1970: 1_700_000_001) }
        )

        let r1 = await service.startRecording(settings: settings)
        XCTAssertEqual(r1, .cancelled)

        let r2 = await service.startRecording(settings: settings)
        XCTAssertEqual(r2, .cancelled)
    }

    @MainActor
    func testRecordingInProgressResetsAfterFailed() async {
        let directory = temporaryDirectory()
        let settings = makeSettings(directory: directory)
        let service = ScreenRecordingService(
            processRunner: { _ in -1 },
            dateProvider: { Date(timeIntervalSince1970: 1_700_000_002) }
        )

        let r1 = await service.startRecording(settings: settings)
        XCTAssertEqual(r1, .failed(L10n.string("capture.recording.processFailed")))

        let r2 = await service.startRecording(settings: settings)
        XCTAssertEqual(r2, .failed(L10n.string("capture.recording.processFailed")))
    }

    // MARK: - invalidOutputDirectory

    @MainActor
    func testInvalidOutputDirectoryReturnsError() async {
        // Use a path that cannot be a directory (a file path as a directory)
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScreenRecFlowTest-\(UUID().uuidString).txt")
        FileManager.default.createFile(atPath: tempFile.path, contents: Data("x".utf8))
        defer { try? FileManager.default.removeItem(at: tempFile) }

        // Try to use the file itself as an output directory - createDirectory will fail
        let defaults = isolatedDefaults()
        let settings = ScreenRecordingSettings(defaults: defaults)
        settings.outputDirectoryPath = tempFile.path

        let service = ScreenRecordingService(
            processRunner: { _ in 0 },
            dateProvider: { Date(timeIntervalSince1970: 1_700_000_003) }
        )

        let result = await service.startRecording(settings: settings)
        XCTAssertEqual(result, .invalidOutputDirectory)
    }

    // MARK: - status -1

    @MainActor
    func testStatusMinusOneReturnsFailed() async {
        let directory = temporaryDirectory()
        let settings = makeSettings(directory: directory)
        let service = ScreenRecordingService(
            processRunner: { _ in -1 },
            dateProvider: { Date(timeIntervalSince1970: 1_700_000_004) }
        )

        let result = await service.startRecording(settings: settings)
        XCTAssertEqual(result, .failed(L10n.string("capture.recording.processFailed")))
    }

    @MainActor
    func testStatusMinusOneRemovesOutputFileIfPresent() async {
        let directory = temporaryDirectory()
        let settings = makeSettings(directory: directory)
        var outputPath: String?
        let service = ScreenRecordingService(
            processRunner: { args in
                outputPath = args.last
                if let p = args.last {
                    try? Data([9]).write(to: URL(fileURLWithPath: p))
                }
                return -1
            },
            dateProvider: { Date(timeIntervalSince1970: 1_700_000_005) }
        )

        _ = await service.startRecording(settings: settings)
        if let path = outputPath {
            XCTAssertFalse(FileManager.default.fileExists(atPath: path), "File should be removed on status -1")
        }
    }

    // MARK: - status 0 + file not created

    @MainActor
    func testStatusZeroWithNoFileReturnsFailed() async {
        let directory = temporaryDirectory()
        let settings = makeSettings(directory: directory)
        let service = ScreenRecordingService(
            processRunner: { _ in 0 }, // Does NOT create a file
            dateProvider: { Date(timeIntervalSince1970: 1_700_000_006) }
        )

        let result = await service.startRecording(settings: settings)
        XCTAssertEqual(result, .failed(L10n.string("capture.recording.outputMissing")))
    }

    // MARK: - unique file naming collision

    @MainActor
    func testUniqueFileNamingCreatesIncrementedSuffixWhenBaseCollides() async {
        let directory = temporaryDirectory()
        let settings = makeSettings(directory: directory)
        let date = Date(timeIntervalSince1970: 1_700_000_007)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: date)

        // Pre-create the base name and the -2 variant to force -3
        let base = directory.appendingPathComponent("TextZ-Window-\(stamp).mov")
        let variant2 = directory.appendingPathComponent("TextZ-Window-\(stamp)-2.mov")
        FileManager.default.createFile(atPath: base.path, contents: Data([1]))
        FileManager.default.createFile(atPath: variant2.path, contents: Data([1]))

        var capturedOutput: URL?
        let service = ScreenRecordingService(
            processRunner: { args in
                if let p = args.last {
                    let url = URL(fileURLWithPath: p)
                    capturedOutput = url
                    try? Data([1]).write(to: url)
                }
                return 0
            },
            dateProvider: { date }
        )

        let result = await service.startRecording(settings: settings)
        guard case let .saved(savedURL) = result else {
            XCTFail("Expected saved, got \(result)")
            return
        }
        XCTAssertTrue(
            savedURL.lastPathComponent.hasSuffix("-3.mov"),
            "Expected -3 suffix, got \(savedURL.lastPathComponent)"
        )
        XCTAssertEqual(capturedOutput?.path, savedURL.path)
    }

    // MARK: - screencaptureArguments static helper

    @MainActor
    func testScreencaptureArgumentsContainsExpectedFlags() {
        let outputURL = URL(fileURLWithPath: "/tmp/test.mov")
        let args = ScreenRecordingService.screencaptureArguments(outputURL: outputURL)
        XCTAssertEqual(args, ["-i", "-v", "-w", "-W", "-x", "/tmp/test.mov"])
    }

    @MainActor
    func testScreencaptureArgumentsLastComponentIsOutputPath() {
        let outputURL = URL(fileURLWithPath: "/tmp/my-recording.mov")
        let args = ScreenRecordingService.screencaptureArguments(outputURL: outputURL)
        XCTAssertEqual(args.last, outputURL.path)
    }

    // MARK: - videoRecorder (ScreenCaptureKit)

    @MainActor
    func testVideoRecorderCancelledSkipsCommandLine() async {
        let directory = temporaryDirectory()
        let settings = makeSettings(directory: directory)
        var runnerCalls = 0
        let service = ScreenRecordingService(
            processRunner: { _ in
                runnerCalls += 1
                return 0
            },
            videoRecorder: { _ in .cancelled },
            dateProvider: { Date(timeIntervalSince1970: 1_700_000_008) }
        )

        let result = await service.startRecording(settings: settings)
        XCTAssertEqual(result, .cancelled)
        XCTAssertEqual(runnerCalls, 0)
    }

    @MainActor
    func testVideoRecorderFailureFallsBackToCommandLine() async {
        let directory = temporaryDirectory()
        let settings = makeSettings(directory: directory)
        var runnerCalls = 0
        let service = ScreenRecordingService(
            processRunner: { args in
                runnerCalls += 1
                if let p = args.last {
                    try? Data([1]).write(to: URL(fileURLWithPath: p))
                }
                return 0
            },
            videoRecorder: { _ in .failed },
            dateProvider: { Date(timeIntervalSince1970: 1_700_000_009) }
        )

        let result = await service.startRecording(settings: settings)
        guard case let .saved(savedURL) = result else {
            XCTFail("Expected saved via CLI fallback, got \(result)")
            return
        }
        XCTAssertEqual(runnerCalls, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: savedURL.path))
    }

    // MARK: - Helpers

    @MainActor
    private func isolatedDefaults() -> UserDefaults {
        let name = "TextZTests-SRSFlow-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    private func temporaryDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SRSFlowTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @MainActor
    private func makeSettings(directory: URL) -> ScreenRecordingSettings {
        let settings = ScreenRecordingSettings(defaults: isolatedDefaults())
        settings.outputDirectoryPath = directory.path
        return settings
    }
}
