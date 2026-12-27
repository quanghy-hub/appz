import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit

/// Quay video một cửa sổ/vùng đã chọn ra `.mov` bằng `SCStream` +
/// `AVAssetWriter` (thay thế `screencapture -v`). Esc hoặc chuột phải để
/// dừng và lưu; lỗi khởi động thì trả `.failed` để caller rơi xuống CLI cũ.
@MainActor
enum ScreenCaptureKitVideoRecorder {
    static func record(to outputURL: URL) async -> ScreenRecordingVideoOutcome {
        let filter: SCContentFilter
        let size: CGSize
        let cropRect: CGRect?
        switch await ScreenCaptureKitCapture.pickWindow() {
        case let .window(window, scale):
            filter = SCContentFilter(desktopIndependentWindow: window)
            size = evenPixelSize(width: window.frame.width * scale, height: window.frame.height * scale)
            cropRect = nil
        case let .region(display, pixelRect):
            filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
            size = evenPixelSize(width: pixelRect.width, height: pixelRect.height)
            cropRect = pixelRect
        case .cancelled:
            return .cancelled
        case .failed:
            return .failed
        }
        return await record(filter: filter, size: size, cropRect: cropRect, to: outputURL)
    }

    /// H.264 cần chiều chẵn.
    private static func evenPixelSize(width: CGFloat, height: CGFloat) -> CGSize {
        func even(_ value: CGFloat) -> CGFloat {
            let rounded = max(2, Int(value.rounded()))
            return CGFloat(rounded - rounded % 2)
        }
        return CGSize(width: even(width), height: even(height))
    }

    private static func record(
        filter: SCContentFilter,
        size: CGSize,
        cropRect: CGRect?,
        to outputURL: URL
    ) async -> ScreenRecordingVideoOutcome {
        try? FileManager.default.removeItem(at: outputURL)

        let config = SCStreamConfiguration()
        config.width = Int(size.width)
        config.height = Int(size.height)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.queueDepth = 8
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.capturesAudio = false
        if let cropRect {
            config.sourceRect = cropRect
        }

        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height)
        ]
        let writer: AVAssetWriter
        let input: AVAssetWriterInput
        let adaptor: AVAssetWriterInputPixelBufferAdaptor
        do {
            writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
            input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            input.expectsMediaDataInRealTime = true
            adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: input,
                sourcePixelBufferAttributes: nil
            )
            guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
                return .failed
            }
            writer.add(input)
        } catch {
            DebugLog.write("video recorder writer failed: \(error.localizedDescription)")
            return .failed
        }

        let gate = StopGate()
        let session = VideoCaptureSession(
            writer: writer,
            input: input,
            adaptor: adaptor,
            gate: gate
        )
        do {
            try session.attach(filter: filter, configuration: config)
            try await session.stream.startCapture()
        } catch {
            DebugLog.write("video recorder start failed: \(error.localizedDescription)")
            return .failed
        }

        let monitors = installStopMonitors(gate: gate)
        let outcome = await withTaskCancellationHandler {
            await gate.wait()
            return await session.finish()
        } onCancel: {
            gate.resume()
        }
        monitors.forEach { NSEvent.removeMonitor($0) }
        return outcome
    }

    private static func installStopMonitors(gate: StopGate) -> [Any] {
        let onEvent: (NSEvent) -> Void = { event in
            if event.type == .keyDown, event.keyCode != 53 { return } // 53 = Escape
            gate.resume()
        }
        var monitors: [Any] = []
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .rightMouseDown], handler: { event in
            onEvent(event)
            return event
        }) {
            monitors.append(local)
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .rightMouseDown], handler: onEvent) {
            monitors.append(global)
        }
        return monitors
    }
}

/// Cổng dừng dùng chung cho phím Esc/chuột phải/huỷ task và lỗi stream.
private final class StopGate: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            lock.lock()
            if stopped {
                lock.unlock()
                cont.resume()
            } else {
                waiters.append(cont)
                lock.unlock()
            }
        }
    }

    func resume() {
        lock.lock()
        stopped = true
        let pending = waiters
        waiters.removeAll()
        lock.unlock()
        pending.forEach { $0.resume() }
    }
}

private final class VideoCaptureSession: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private(set) var stream: SCStream!
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let gate: StopGate
    private let queue = DispatchQueue(label: "textz.screen-recording")
    private var started = false
    private var finished = false
    private var framesWritten = 0
    private var fatalError = false

    init(
        writer: AVAssetWriter,
        input: AVAssetWriterInput,
        adaptor: AVAssetWriterInputPixelBufferAdaptor,
        gate: StopGate
    ) {
        self.writer = writer
        self.input = input
        self.adaptor = adaptor
        self.gate = gate
    }

    func attach(filter: SCContentFilter, configuration: SCStreamConfiguration) throws {
        // SDK 27 truyền delegate ngay khi tạo stream, không còn property `.delegate`.
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        self.stream = stream
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
    }

    func stream(_: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, CMSampleBufferGetNumSamples(sampleBuffer) > 0,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else { return }
        // Callback đã chạy trên `queue` nối tiếp khai báo khi đăng ký output.
        append(pixelBuffer, pts: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
    }

    func stream(_: SCStream, didStopWithError error: Error) {
        DebugLog.write("video recorder stream stopped: \(error.localizedDescription)")
        queue.async { [self] in fatalError = true }
        gate.resume()
    }

    private func append(_ pixelBuffer: CVPixelBuffer, pts: CMTime) {
        guard !finished else { return }
        if !started {
            guard writer.startWriting() else {
                fatalError = true
                gate.resume()
                return
            }
            writer.startSession(atSourceTime: pts)
            started = true
        }
        guard input.isReadyForMoreMediaData else { return }
        if adaptor.append(pixelBuffer, withPresentationTime: pts) {
            framesWritten += 1
        }
    }

    private struct FinishSnapshot {
        let started: Bool
        let frames: Int
        let failed: Bool
    }

    func finish() async -> ScreenRecordingVideoOutcome {
        try? await stream.stopCapture()
        let snapshot: FinishSnapshot = queue.sync {
            finished = true
            return FinishSnapshot(started: started, frames: framesWritten, failed: fatalError)
        }
        guard snapshot.started, snapshot.frames > 0, !snapshot.failed else {
            writer.cancelWriting()
            return .failed
        }
        input.markAsFinished()
        do {
            try await writer.finishWriting()
            return .saved
        } catch {
            DebugLog.write("video recorder finish failed: \(error.localizedDescription)")
            return .failed
        }
    }
}
