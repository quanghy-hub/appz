import AppKit
import OSLog

public typealias ScreenCaptureContentRunner = ([String], URL) async -> Data?
public typealias ScreenCapturePermissionChecker = () -> ScreenCapturePermission.Decision
public typealias ScreenCapturePermissionDeniedHandler = @MainActor () -> Void
typealias ScreenCaptureMonitorFactory = @MainActor (@escaping () -> Void) -> ScreenCaptureRightClickCancelMonitor

@MainActor
public final class ScreenCaptureService {
    public static let shared = ScreenCaptureService()

    private static let logger = Logger(subsystem: "com.best.textz", category: "ScreenCapture")
    private let contentRunner: ScreenCaptureContentRunner
    private let permissionChecker: ScreenCapturePermissionChecker
    private let onPermissionDenied: ScreenCapturePermissionDeniedHandler?

    public init(
        contentRunner: @escaping ScreenCaptureContentRunner = { await ScreenCaptureService.runCapture(arguments: $0, temporaryURL: $1) },
        permissionChecker: @escaping ScreenCapturePermissionChecker = { ScreenCapturePermission.checkAccess() },
        onPermissionDenied: ScreenCapturePermissionDeniedHandler? = { PermissionWindowController.shared.show() }
    ) {
        self.contentRunner = contentRunner
        self.permissionChecker = permissionChecker
        self.onPermissionDenied = onPermissionDenied
    }

    public func captureScreenRegionImage() async -> NSImage? {
        guard let content = await captureContent(prefix: "TextZ-OCR", options: Self.screenRegionImageOptions) else {
            return nil
        }

        return content.image
    }

    public func captureScreenRegionContent(prefix: String) async -> (image: NSImage, data: Data?)? {
        await captureContent(prefix: prefix, options: Self.screenRegionContentOptions)
    }

    public func captureWindowContent(prefix: String) async -> (image: NSImage, data: Data?)? {
        await captureContent(prefix: "\(prefix)-Window", options: Self.windowContentOptions)
    }

    public static let screenRegionImageOptions = ["-i"]
    public static let screenRegionContentOptions = ["-i", "-x"]
    public static let windowContentOptions = ["-i", "-w", "-x"]

    private func captureContent(prefix: String, options: [String]) async -> (image: NSImage, data: Data?)? {
        let decision = permissionChecker()
        switch decision {
        case .proceed:
            break
        case .promptShownWaitForUser:
            return nil
        case .denied:
            Self.logger.error("ScreenCapture permission denied — opening permission modal")
            await MainActor.run {
                onPermissionDenied?()
            }
            return nil
        }

        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString).png")

        let arguments = options + [temporaryURL.path]
        guard let data = await contentRunner(arguments, temporaryURL),
              let image = NSImage(data: data)
        else {
            return nil
        }

        return (image, data)
    }

    /// Capture via ScreenCaptureKit (custom selection overlay); on any
    /// ScreenCaptureKit failure fall back to the `screencapture` CLI. A user
    /// cancel (Esc/right-click) returns nil without falling back.
    public static func runCapture(arguments: [String], temporaryURL: URL) async -> Data? {
        switch await ScreenCaptureKitCapture.capture(windowMode: arguments.contains("-w")) {
        case let .image(image):
            ScreenCaptureKitCapture.pngData(from: image)
        case .cancelled:
            nil
        case .failed:
            await runScreencapture(arguments: arguments, temporaryURL: temporaryURL)
        }
    }

    /// Run screencapture using the production defaults (public entry point for the content-runner closure).
    public static func runScreencapture(arguments: [String], temporaryURL: URL) async -> Data? {
        await runScreencapture(arguments: arguments, temporaryURL: temporaryURL, launcher: ScreencaptureProcessLauncher.live)
    }

    /// Run `/usr/sbin/screencapture` through the given launcher and monitor factory.
    ///
    /// - Parameters:
    ///   - arguments: Arguments forwarded to screencapture, **including** the destination path.
    ///   - temporaryURL: Where screencapture writes its output; read and deleted after exit.
    ///   - launcher: Provides the process handle (default: live production launcher).
    ///   - monitorFactory: Creates the right-click cancel monitor (default: live monitor).
    static func runScreencapture(
        arguments: [String],
        temporaryURL: URL,
        launcher: ScreencaptureProcessLaunching = ScreencaptureProcessLauncher.live,
        monitorFactory: ScreenCaptureMonitorFactory = { handler in ScreenCaptureRightClickCancelMonitor(cancelCapture: handler) }
    ) async -> Data? {
        var handle = launcher.makeProcess(arguments: arguments)
        let cancelGate = ScreencaptureCancelGate()
        let cancellationMonitor = monitorFactory {
            if handle.isRunning {
                handle.terminate()
            }
        }

        cancellationMonitor.start()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
                handle.terminationHandler = { status in
                    let data = status == 0 ? try? Data(contentsOf: temporaryURL) : nil
                    try? FileManager.default.removeItem(at: temporaryURL)

                    Task { @MainActor in
                        cancellationMonitor.stop()
                        continuation.resume(returning: data)
                    }
                }

                guard cancelGate.beginLaunch() else {
                    try? FileManager.default.removeItem(at: temporaryURL)
                    Task { @MainActor in
                        cancellationMonitor.stop()
                    }
                    continuation.resume(returning: nil)
                    return
                }

                do {
                    try handle.run()
                } catch {
                    try? FileManager.default.removeItem(at: temporaryURL)
                    Task { @MainActor in
                        cancellationMonitor.stop()
                    }
                    continuation.resume(returning: nil)
                }
            }
        } onCancel: {
            if cancelGate.cancel(), handle.isRunning {
                handle.terminate()
            }
            Task { @MainActor in
                cancellationMonitor.stop()
            }
        }
    }
}
