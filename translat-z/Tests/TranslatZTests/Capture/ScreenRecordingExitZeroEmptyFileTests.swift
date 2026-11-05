import Foundation
@testable import TranslatZ
import XCTest

final class ScreenRecordingExitZeroEmptyFileTests: XCTestCase {
    @MainActor
    func testScreenRecordingExitZeroWithEmptyFileReturnsFailed() async {
        let directory = temporaryDirectory()
        let settings = ScreenRecordingSettings(defaults: isolatedDefaults())
        settings.outputDirectoryPath = directory.path

        let service = ScreenRecordingService(
            processRunner: { arguments in
                if let outputPath = arguments.last {
                    // Create an empty file (0 bytes)
                    FileManager.default.createFile(atPath: outputPath, contents: Data())
                }
                return 0
            },
            dateProvider: { Date(timeIntervalSince1970: 1_700_000_000) }
        )

        let result = await service.startRecording(settings: settings)
        XCTAssertEqual(result, .failed("Output file is missing or empty"))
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
