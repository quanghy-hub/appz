import AVFoundation
import Foundation

/// Thu micro ở 16 kHz mono Float32. Tap lấy format gốc của phần cứng rồi resample
/// bằng AVAudioConverter — ép format lạ vào installTap làm AVAudioEngine treo.
final class AudioRecorder: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private let outputFormat: AVAudioFormat? = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: Double(AudioPCM.sampleRate),
        channels: 1,
        interleaved: false
    )
    private var running = false
    /// Converter chỉ sống trong một phiên thu: tạo ở `start()`, giải phóng ở `stop()`.
    /// Tap chạy trên audio thread nên mọi truy cập đều phải đi qua `lock`.
    private var converter: AVAudioConverter?
    private var converterSource: AVAudioFormat?
    private var configObserver: NSObjectProtocol?

    /// Gọi trên main thread với từng buffer ~100 ms.
    var onSamples: (@Sendable ([Float]) -> Void)?

    deinit {
        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
        }
    }

    static func microphoneAuthorization() -> MicrophoneAuthorization {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            .granted
        case .denied:
            .denied
        case .undetermined:
            .undetermined
        @unknown default:
            .denied
        }
    }

    /// Không chờ vô hạn: macOS đôi khi không hiện prompt (app menu bar, chưa active).
    /// Sau 8 giây vẫn chưa trả lời thì coi như chưa cấp và để UI mở System Settings.
    static func requestMicrophonePermission() async -> Bool {
        switch microphoneAuthorization() {
        case .granted:
            true
        case .denied:
            false
        case .undetermined:
            // Bên nào tới trước thì resume; bên còn lại thấy continuation đã nil nên bỏ qua.
            await withCheckedContinuation { continuation in
                // Guard resume-once: callback của hệ thống và timer có thể cùng tới (hoặc không bao giờ tới).
                let wait = OnceResumeBox<Bool>(continuation)
                AVAudioApplication.requestRecordPermission { granted in
                    wait.resume(with: granted)
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + 8) {
                    wait.resume(with: false)
                }
            }
        }
    }

    func start() throws {
        lock.lock()
        let alreadyRunning = running
        lock.unlock()
        guard !alreadyRunning else { return }

        let input = engine.inputNode
        let source = input.outputFormat(forBus: 0)
        lock.lock()
        converterSource = source
        converter = outputFormat.flatMap { AVAudioConverter(from: source, to: $0) }
        lock.unlock()

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1600, format: nil) { [weak self] buffer, _ in
            guard let self else { return }
            if let samples = convert(buffer), !samples.isEmpty {
                onSamples?(samples)
            }
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            // Không start được thì tap đã cài phải gỡ ngay, nếu không nó giữ engine sống mãi.
            input.removeTap(onBus: 0)
            lock.lock()
            converter = nil
            converterSource = nil
            lock.unlock()
            throw error
        }
        DebugLog.write("recorder started @\(input.outputFormat(forBus: 0).sampleRate)Hz")
        lock.lock()
        running = true
        lock.unlock()
        if configObserver == nil {
            configObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange,
                object: engine,
                queue: nil
            ) { [weak self] _ in
                guard let self else { return }
                DebugLog.write("recorder audio configuration changed; stopping tap cleanly")
                _ = stopAndDrain()
            }
        }
    }

    func stop() {
        let tail = stopAndDrain()
        if !tail.isEmpty {
            onSamples?(tail)
        }
    }

    /// Dừng engine, gỡ tap và trả về đuôi SRC trực tiếp để `end()` đẩy vào session
    /// đồng bộ trước khi đổi sang `.processing` (tránh rơi tail qua async `Task`).
    func stopAndDrain() -> [Float] {
        lock.lock()
        let wasRunning = running
        running = false
        lock.unlock()
        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
            self.configObserver = nil
        }
        guard wasRunning else { return [] }
        // Gỡ tap và dừng engine trước khi drain để audio thread không tạo lại converter hay phát mẫu sau tail.
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        return drainConverter()
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> [Float]? {
        guard let target = outputFormat else { return nil }
        lock.lock()
        defer { lock.unlock() }
        let source = buffer.format
        let needsConverter = converter == nil
            || converterSource?.sampleRate != source.sampleRate
            || converterSource?.channelCount != source.channelCount
            || converterSource?.commonFormat != source.commonFormat
            || converterSource?.isInterleaved != source.isInterleaved
        if needsConverter {
            converter = AVAudioConverter(from: source, to: target)
            converterSource = source
        }
        guard let converter else { return nil }
        return Self.resample(buffer, with: converter, to: target)
    }

    /// Đẩy nốt đuôi còn kẹt trong SRC rồi bỏ converter, trước khi gỡ tap trong `stop()`.
    private func drainConverter() -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        let active = converter
        let target = outputFormat
        converter = nil
        converterSource = nil
        guard let active, let target else { return [] }
        var drained: [Float] = []
        // SRC chỉ nhả vài buffer đuôi; giới hạn vòng lặp phòng khi nó không kết thúc.
        for _ in 0 ..< 16 {
            guard let output = AVAudioPCMBuffer(
                pcmFormat: target,
                frameCapacity: AVAudioFrameCount(target.sampleRate)
            ) else { break }
            var conversionError: NSError?
            let status = active.convert(to: output, error: &conversionError) { _, outStatus in
                outStatus.pointee = .endOfStream
                return nil
            }
            if let channel = output.floatChannelData?[0], output.frameLength > 0 {
                drained.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
            }
            guard status == .haveData else { break }
        }
        return drained
    }

    /// Resample một buffer phần cứng sang 16 kHz mono Float32. Chỉ gọi khi đang giữ `lock`.
    private static func resample(
        _ buffer: AVAudioPCMBuffer,
        with converter: AVAudioConverter,
        to target: AVAudioFormat
    ) -> [Float]? {
        let sourceRate = buffer.format.sampleRate
        guard sourceRate > 0, buffer.frameLength > 0 else { return nil }
        let ratio = target.sampleRate / sourceRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 16
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }

        var consumed = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, let channel = output.floatChannelData?[0] else { return nil }
        return Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
    }
}
