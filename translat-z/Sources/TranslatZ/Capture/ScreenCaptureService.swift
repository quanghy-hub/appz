import AppKit

public typealias ScreenCaptureContentRunner = ([String], URL) async -> Data?
public typealias ScreenCapturePermissionChecker = () -> ScreenCapturePermission.Decision
public typealias ScreenCapturePermissionDeniedHandler = @MainActor () -> Void

@MainActor
public final class ScreenCaptureService {
    public static let shared = ScreenCaptureService()

    private let contentRunner: ScreenCaptureContentRunner
    private let permissionChecker: ScreenCapturePermissionChecker
    private let onPermissionDenied: ScreenCapturePermissionDeniedHandler?

    public init(
        contentRunner: @escaping ScreenCaptureContentRunner = ScreenCaptureService.runScreencapture(arguments:temporaryURL:),
        permissionChecker: @escaping ScreenCapturePermissionChecker = { ScreenCapturePermission.checkAccess() },
        onPermissionDenied: ScreenCapturePermissionDeniedHandler? = { PermissionWindowController.shared.show() }
    ) {
        self.contentRunner = contentRunner
        self.permissionChecker = permissionChecker
        self.onPermissionDenied = onPermissionDenied
    }

    public convenience init(
        contentRunner: @escaping ScreenCaptureContentRunner = ScreenCaptureService.runScreencapture(arguments:temporaryURL:),
        permissionChecker: @escaping () -> Bool,
        onPermissionDenied: ScreenCapturePermissionDeniedHandler? = { PermissionWindowController.shared.show() }
    ) {
        self.init(
            contentRunner: contentRunner,
            permissionChecker: { permissionChecker() ? .proceed : .denied },
            onPermissionDenied: onPermissionDenied
        )
    }

    public func captureScreenRegionImage() async -> NSImage? {
        guard let content = await captureContent(prefix: "TranslatZ-OCR", options: Self.screenRegionImageOptions) else {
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
            print("[TranslatZ] ScreenCapture permission denied — opening permission modal")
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

    public static func runScreencapture(arguments: [String], temporaryURL: URL) async -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = arguments
        let cancellationMonitor = ScreenCaptureRightClickCancelMonitor {
            if process.isRunning {
                process.terminate()
            }
        }

        cancellationMonitor.start()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                process.terminationHandler = { process in
                    let data = process.terminationStatus == 0 ? try? Data(contentsOf: temporaryURL) : nil
                    try? FileManager.default.removeItem(at: temporaryURL)

                    Task { @MainActor in
                        cancellationMonitor.stop()
                        continuation.resume(returning: data)
                    }
                }

                do {
                    try process.run()
                } catch {
                    try? FileManager.default.removeItem(at: temporaryURL)
                    Task { @MainActor in
                        cancellationMonitor.stop()
                    }
                    continuation.resume(returning: nil)
                }
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
            Task { @MainActor in
                cancellationMonitor.stop()
            }
        }
    }
}
