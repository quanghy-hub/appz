@testable import TranslatZ
import XCTest

final class ScreenRecordingTests: XCTestCase {
    @MainActor
    func testScreenRecordingSettingsDefaultsToDownloads() {
        let settings = ScreenRecordingSettings(defaults: isolatedDefaults())

        XCTAssertEqual(settings.outputDirectoryPath, ScreenRecordingSettings.defaultOutputDirectoryPath())
        XCTAssertEqual(settings.windowShortcutText, "control+option+w")
        XCTAssertNotNil(settings.windowShortcut)
    }

    @MainActor
    func testScreenRecordingSettingsPersistsCustomOutputDirectory() {
        let defaults = isolatedDefaults()
        let directory = temporaryDirectory()
        let settings = ScreenRecordingSettings(defaults: defaults)

        settings.outputDirectoryPath = directory.path

        let reloaded = ScreenRecordingSettings(defaults: defaults)
        XCTAssertEqual(reloaded.outputDirectoryPath, directory.path)
        XCTAssertEqual(reloaded.resolvedOutputDirectoryURL().path, directory.path)
    }

    @MainActor
    func testScreenRecordingSettingsResolvesEmptyOutputDirectoryToDownloads() {
        let settings = ScreenRecordingSettings(defaults: isolatedDefaults())

        settings.outputDirectoryPath = "   "

        XCTAssertEqual(settings.resolvedOutputDirectoryURL().path, ScreenRecordingSettings.defaultOutputDirectoryPath())
    }

    @MainActor
    func testScreenRecordingServiceBuildsWindowCommand() async {
        let directory = temporaryDirectory()
        let settings = ScreenRecordingSettings(defaults: isolatedDefaults())
        settings.outputDirectoryPath = directory.path
        var capturedArguments: [String] = []

        let service = ScreenRecordingService(
            processRunner: { arguments in
                capturedArguments = arguments
                if let outputPath = arguments.last {
                    try? Data([1]).write(to: URL(fileURLWithPath: outputPath))
                }
                return 0
            },
            dateProvider: { Date(timeIntervalSince1970: 1_700_000_000) }
        )

        let result = await service.startRecording(settings: settings)

        guard case let .saved(outputURL) = result else {
            XCTFail("Expected saved recording, got \(result)")
            return
        }

        XCTAssertEqual(Array(capturedArguments.prefix(5)), ["-i", "-v", "-w", "-W", "-x"])
        XCTAssertEqual(capturedArguments.last, outputURL.path)
        XCTAssertTrue(outputURL.lastPathComponent.hasPrefix("TranslatZ-Window-"))
        XCTAssertEqual(outputURL.pathExtension, "mov")
    }

    @MainActor
    func testScreenRecordingServiceRemovesCancelledOutput() async {
        let directory = temporaryDirectory()
        let settings = ScreenRecordingSettings(defaults: isolatedDefaults())
        settings.outputDirectoryPath = directory.path
        var outputURL: URL?

        let service = ScreenRecordingService(
            processRunner: { arguments in
                if let outputPath = arguments.last {
                    let url = URL(fileURLWithPath: outputPath)
                    outputURL = url
                    try? Data([1]).write(to: url)
                }
                return 1
            },
            dateProvider: { Date(timeIntervalSince1970: 1_700_000_000) }
        )

        let result = await service.startRecording(settings: settings)

        XCTAssertEqual(result, .cancelled)
        XCTAssertEqual(outputURL.map { FileManager.default.fileExists(atPath: $0.path) }, false)
    }

    @MainActor
    func testScreenRecordingServiceKeepsExistingRecordingWithSameTimestamp() async {
        let directory = temporaryDirectory()
        let settings = ScreenRecordingSettings(defaults: isolatedDefaults())
        settings.outputDirectoryPath = directory.path
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        // Format with the same settings as ScreenRecordingService (local tz) so the
        // fixture actually collides with the service's candidate name on any machine.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: date)
        let existingURL = directory.appendingPathComponent("TranslatZ-Window-\(stamp).mov")
        try? Data([9]).write(to: existingURL)

        let service = ScreenRecordingService(
            processRunner: { arguments in
                try? Data([1]).write(to: URL(fileURLWithPath: arguments.last!))
                return 1
            },
            dateProvider: { date }
        )

        let result = await service.startRecording(settings: settings)
        XCTAssertEqual(result, .cancelled)
        XCTAssertEqual(try? Data(contentsOf: existingURL), Data([9]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("TranslatZ-Window-\(stamp)-2.mov").path))
    }

    private func isolatedDefaults() -> UserDefaults {
        let suiteName = "TranslatZTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    private func temporaryDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("TranslatZTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
