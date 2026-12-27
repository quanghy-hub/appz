import Foundation

public enum ScreenRecordingResult: Equatable, Sendable {
    case saved(URL)
    case cancelled
    case alreadyRecording
    case invalidOutputDirectory
    /// Thiếu quyền Screen Recording: caller mở cửa sổ quyền để người dùng cấp.
    case permissionDenied
    case failed(String)
}

public typealias ScreenRecordingProcessRunner = ([String]) async -> Int32

/// Kết quả của recorder video (ScreenCaptureKit) — tách khỏi
/// `ScreenRecordingResult` vì recorder không tự xử lý permission/thư mục;
/// service map sang result công khai sau khi kiểm tra file.
public enum ScreenRecordingVideoOutcome: Equatable, Sendable {
    case saved
    case cancelled
    case failed
}

public typealias ScreenRecordingVideoRecorder = (URL) async -> ScreenRecordingVideoOutcome

@MainActor
public final class ScreenRecordingService {
    /// Instance production: luôn kiểm tra quyền Screen Recording trước khi ghi.
    public static let shared = ScreenRecordingService(
        permissionChecker: { ScreenCapturePermission.checkAccess() == .proceed },
        videoRecorder: { await ScreenCaptureKitVideoRecorder.record(to: $0) }
    )

    private let fileManager: FileManager
    private let processRunner: ScreenRecordingProcessRunner
    private let permissionChecker: () -> Bool
    private let videoRecorder: ScreenRecordingVideoRecorder?
    private let dateProvider: () -> Date
    private let dateFormatter: DateFormatter
    private var recordingInProgress = false

    public init(
        fileManager: FileManager = .default,
        processRunner: @escaping ScreenRecordingProcessRunner = { await ScreenRecordingService.runScreencapture(arguments: $0) },
        // Mặc định không chặn (tests tiêm processRunner giả); `shared` truyền checker thật.
        permissionChecker: @escaping () -> Bool = { true },
        // Mặc định nil (tests dùng CLI giả); `shared` truyền recorder ScreenCaptureKit thật.
        videoRecorder: ScreenRecordingVideoRecorder? = nil,
        dateProvider: @escaping () -> Date = Date.init
    ) {
        self.fileManager = fileManager
        self.processRunner = processRunner
        self.permissionChecker = permissionChecker
        self.videoRecorder = videoRecorder
        self.dateProvider = dateProvider

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        dateFormatter = formatter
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

        // Preflight quyền trước khi mở luồng ghi: thiếu quyền thì screencapture chết lặng
        // (file rỗng) rất khó hiểu; trả case riêng để caller mở cửa sổ quyền xử lý.
        guard permissionChecker() else {
            return .permissionDenied
        }

        recordingInProgress = true
        defer {
            recordingInProgress = false
        }

        let outputURL = makeOutputURL(directoryURL: outputDirectoryURL, date: dateProvider())

        // Recorder ScreenCaptureKit chạy trước: huỷ bởi người dùng thì dừng hẳn,
        // lỗi thì rơi xuống CLI cũ bên dưới (file dở dang bị xoá trước).
        if let videoRecorder {
            switch await videoRecorder(outputURL) {
            case .saved:
                if fileIsNonEmpty(outputURL) {
                    return .saved(outputURL)
                }
                removeRecordingFile(at: outputURL)
            case .cancelled:
                removeRecordingFile(at: outputURL)
                return .cancelled
            case .failed:
                removeRecordingFile(at: outputURL)
            }
        }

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
        let baseName = "TextZ-Window-\(dateFormatter.string(from: date))"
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
        let cancelGate = ScreencaptureCancelGate()

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
                handle.terminationHandler = { status in
                    continuation.resume(returning: status)
                }

                guard cancelGate.beginLaunch() else {
                    continuation.resume(returning: -1)
                    return
                }

                do {
                    try handle.run()
                } catch {
                    continuation.resume(returning: -1)
                }
            }
        } onCancel: {
            if cancelGate.cancel(), handle.isRunning {
                handle.terminate()
            }
        }
    }
}
