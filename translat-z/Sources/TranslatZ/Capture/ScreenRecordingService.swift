import Foundation

public enum ScreenRecordingResult: Equatable, Sendable {
    case saved(URL)
    case cancelled
    case alreadyRecording
    case invalidOutputDirectory
    case failed
}

public typealias ScreenRecordingProcessRunner = ([String]) async -> Int32

@MainActor
public final class ScreenRecordingService {
    public static let shared = ScreenRecordingService()

    private let fileManager: FileManager
    private let processRunner: ScreenRecordingProcessRunner
    private let dateProvider: () -> Date
    private var recordingInProgress = false

    public init(
        fileManager: FileManager = .default,
        processRunner: @escaping ScreenRecordingProcessRunner = ScreenRecordingService.runScreencapture(arguments:),
        dateProvider: @escaping () -> Date = Date.init
    ) {
        self.fileManager = fileManager
        self.processRunner = processRunner
        self.dateProvider = dateProvider
    }

    public func startRecording(
        settings: ScreenRecordingSettings
    ) async -> ScreenRecordingResult {
        guard !recordingInProgress else {
            return .alreadyRecording
        }

        guard let outputDirectoryURL = prepareOutputDirectory(settings.resolvedOutputDirectoryURL()) else {
            return .invalidOutputDirectory
        }

        recordingInProgress = true
        defer {
            recordingInProgress = false
        }

        let outputURL = makeOutputURL(directoryURL: outputDirectoryURL, date: dateProvider())
        let arguments = Self.screencaptureArguments(outputURL: outputURL)
        let status = await processRunner(arguments)

        guard status != -1 else {
            removeRecordingFile(at: outputURL)
            return .failed
        }

        guard status == 0 else {
            removeRecordingFile(at: outputURL)
            return .cancelled
        }

        guard fileIsNonEmpty(outputURL) else {
            removeRecordingFile(at: outputURL)
            return .cancelled
        }

        return .saved(outputURL)
    }

    private func prepareOutputDirectory(_ directoryURL: URL) -> URL? {
        do {
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        } catch {
            return nil
        }

        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: directoryURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              fileManager.isWritableFile(atPath: directoryURL.path)
        else {
            return nil
        }

        return directoryURL
    }

    private func makeOutputURL(directoryURL: URL, date: Date) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"

        let baseName = "TranslatZ-Window-\(formatter.string(from: date))"
        var candidate = directoryURL.appendingPathComponent(baseName).appendingPathExtension("mov")
        var suffix = 2

        while fileManager.fileExists(atPath: candidate.path) {
            candidate = directoryURL
                .appendingPathComponent("\(baseName)-\(suffix)")
                .appendingPathExtension("mov")
            suffix += 1
        }

        return candidate
    }

    private func fileIsNonEmpty(_ url: URL) -> Bool {
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let fileSize = attributes[.size] as? NSNumber
        else {
            return false
        }

        return fileSize.int64Value > 0
    }

    private func removeRecordingFile(at url: URL) {
        try? fileManager.removeItem(at: url)
    }

    public static func screencaptureArguments(outputURL: URL) -> [String] {
        ["-i", "-v", "-w", "-W", "-x", outputURL.path]
    }

    public static func runScreencapture(arguments: [String]) async -> Int32 {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = arguments
            process.terminationHandler = { process in
                continuation.resume(returning: process.terminationStatus)
            }

            do {
                try process.run()
            } catch {
                continuation.resume(returning: -1)
            }
        }
    }
}
