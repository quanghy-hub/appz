import Foundation

public enum ScreenRecordingResult: Equatable, Sendable {
    case saved(URL)
    case cancelled
    case alreadyRecording
    case invalidOutputDirectory
    case failed(String)
}

public protocol ScreenRecordingProcessRunning: Sendable {
    func run(arguments: [String]) async -> Int32
}

public struct DefaultScreenRecordingProcessRunner: ScreenRecordingProcessRunning {
    public init() {}

    public func run(arguments: [String]) async -> Int32 {
        await ScreenRecordingService.runScreencapture(arguments: arguments)
    }
}

public typealias ScreenRecordingProcessRunner = ([String]) async -> Int32

@MainActor
public final class ScreenRecordingService {
    public static let shared = ScreenRecordingService()

    private let fileManager: FileManager
    private let processRunner: ScreenRecordingProcessRunner
    private let dateProvider: () -> Date
    private let dateFormatter: DateFormatter
    private var recordingInProgress = false

    public init(
        fileManager: FileManager = .default,
        processRunner: @escaping ScreenRecordingProcessRunner = { await ScreenRecordingService.runScreencapture(arguments: $0) },
        dateProvider: @escaping () -> Date = Date.init
    ) {
        self.fileManager = fileManager
        self.processRunner = processRunner
        self.dateProvider = dateProvider

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        dateFormatter = formatter
    }

    public convenience init(
        fileManager: FileManager = .default,
        runner: some ScreenRecordingProcessRunning,
        dateProvider: @escaping () -> Date = Date.init
    ) {
        self.init(
            fileManager: fileManager,
            processRunner: { await runner.run(arguments: $0) },
            dateProvider: dateProvider
        )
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
            return .failed(L10n.string("capture.recording.processFailed"))
        }

        if status == 0 {
            guard fileIsNonEmpty(outputURL) else {
                removeRecordingFile(at: outputURL)
                return .failed(L10n.string("capture.recording.outputMissing"))
            }
            return .saved(outputURL)
        } else {
            // Non-zero exit status (e.g. user pressed ESC to cancel screencapture)
            removeRecordingFile(at: outputURL)
            return .cancelled
        }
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
        let baseName = "TranslatZ-Window-\(dateFormatter.string(from: date))"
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

    public static func runScreencapture(
        arguments: [String],
        launcher: ScreencaptureProcessLaunching = ScreencaptureProcessLauncher.live
    ) async -> Int32 {
        var handle = launcher.makeProcess(arguments: arguments)

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
                handle.terminationHandler = { status in
                    continuation.resume(returning: status)
                }

                do {
                    try handle.run()
                } catch {
                    continuation.resume(returning: -1)
                }
            }
        } onCancel: {
            if handle.isRunning {
                handle.terminate()
            }
        }
    }
}
