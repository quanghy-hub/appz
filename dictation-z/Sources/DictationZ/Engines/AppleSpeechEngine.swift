import AVFoundation
import Foundation
import Speech

/// Offline bằng Apple `SFSpeechRecognizer` locale `vi_VN`, bắt buộc on-device.
/// Không trộn được tiếng Anh giữa câu — chỉ là lưới an toàn khi mất mạng.
@MainActor
final class AppleSpeechEngine: TranscriptionEngine {
    let kind: EngineKind = .apple
    var onPartial: ((String) -> Void)?

    /// Lỗi đã phân loại: huỷ/không có tiếng nói thì coi như audio rỗng.
    private enum RecognitionFailure: Sendable {
        case cancelledOrNoSpeech
        case real
    }

    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var latest = ""
    private var finished = false
    private var failure: RecognitionFailure?
    private var format: AVAudioFormat?
    /// Tăng mỗi phiên; callback của phiên cũ (đã huỷ/bị thay) bị bỏ qua.
    private var generation = 0
    /// Waiter đang chờ kết quả cuối; được đánh thức khi final/lỗi/huỷ (không polling).
    private var finalWaiters: [CheckedContinuation<Void, Never>] = []

    init(locale: Locale = Locale(identifier: "vi_VN")) {
        recognizer = SFSpeechRecognizer(locale: locale)
    }

    func begin(vocabulary: [String]) async throws {
        // Phiên trước (nếu còn) phải dừng trước khi mở phiên mới.
        stopSession()

        // Chưa cấp quyền thì báo ngay (không await) để UI xin quyền thay vì chờ vô vọng.
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            DebugLog.write("apple begin speech auth=\(SFSpeechRecognizer.authorizationStatus().rawValue)")
            throw DictationError.speechPermissionDenied
        }

        // Chỉ đòi on-device: bản server phải có mạng và không đảm bảo riêng tư.
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            DebugLog.write("apple begin no on-device recognizer")
            throw DictationError.engineUnavailable(.apple)
        }
        // `isAvailable` phản ánh mạng/server nên chỉ log để chẩn đoán, không dùng để chặn.
        let locales = SFSpeechRecognizer.supportedLocales().map(\.identifier).sorted().joined(separator: ",")
        DebugLog.write("apple begin isAvailable=\(recognizer.isAvailable) supportedLocales=\(locales)")

        latest = ""
        finished = false
        failure = nil

        guard let audioFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Double(AudioPCM.sampleRate),
            channels: 1,
            interleaved: false
        ) else { throw DictationError.engineUnavailable(.apple) }
        format = audioFormat

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.contextualStrings = vocabulary
        self.request = request

        let token = generation
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failure = error.map(Self.classify)
            if let error {
                DebugLog.write("apple recognition error: \(error.localizedDescription)")
            }
            Task { @MainActor [weak self] in
                self?.handle(text: text, isFinal: isFinal, failure: failure, generation: token)
            }
        }
    }

    func append(_ samples: [Float]) async {
        guard let request, let format, !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))
        else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        guard let channel = buffer.floatChannelData?[0] else { return }
        let copied = samples.withUnsafeBufferPointer { source -> Bool in
            guard let baseAddress = source.baseAddress else { return false }
            channel.update(from: baseAddress, count: samples.count)
            return true
        }
        guard copied else { return }
        request.append(buffer)
    }

    func end() async throws -> String {
        request?.endAudio()
        if !finished {
            await waitForFinal()
        }
        // Bị huỷ (thả phím/đổi phiên) thì dừng ngay thay vì trả partial của lượt đã huỷ.
        if !finished, Task.isCancelled {
            stopSession()
            throw DictationError.cancelled
        }
        // Hết thời gian chờ: chốt phiên nhưng vẫn giữ partial cuối làm kết quả dự phòng.
        stopSession()

        let text = latest.trimmingCharacters(in: .whitespacesAndNewlines)
        // Có chữ rồi thì lỗi nhận dạng (kể cả lỗi thật) không được làm mất transcript.
        if !text.isEmpty {
            return text
        }
        if let failure {
            switch failure {
            case .cancelledOrNoSpeech:
                throw DictationError.emptyAudio
            case .real:
                throw DictationError.engineUnavailable(.apple)
            }
        }
        throw DictationError.emptyAudio
    }

    func cancel() async {
        stopSession()
        latest = ""
        finished = false
        failure = nil
    }

    /// Dừng task/request hiện tại và vô hiệu hoá callback của phiên cũ.
    private func stopSession() {
        generation += 1
        task?.cancel()
        task = nil
        request = nil
        // Không để waiter treo khi phiên đã dừng.
        resumeFinalWaiters()
    }

    /// Chờ kết quả cuối bằng continuation; trần 3s như polling trước đây để không bao giờ treo.
    private func waitForFinal() async {
        if finished {
            return
        }

        let timeoutTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(3))
            } catch {
                // Bị huỷ: đã có tín hiệu khác đánh thức waiter.
                return
            }
            guard let self, !finished else { return }
            resumeFinalWaiters()
        }
        defer { timeoutTask.cancel() }

        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // Kết quả cuối có thể tới giữa lúc kiểm tra và lúc đăng ký waiter.
                if finished {
                    continuation.resume()
                } else {
                    finalWaiters.append(continuation)
                }
            }
        } onCancel: {
            // Handler không ở MainActor: hop sang MainActor để resume waiter.
            Task { @MainActor [weak self] in self?.resumeFinalWaiters() }
        }
    }

    /// Đánh thức mọi waiter đang chờ kết quả cuối (final, lỗi, timeout hoặc dừng phiên).
    private func resumeFinalWaiters() {
        guard !finalWaiters.isEmpty else { return }
        let waiters = finalWaiters
        finalWaiters.removeAll()
        for waiter in waiters {
            waiter.resume()
        }
    }

    private func handle(text: String?, isFinal: Bool, failure: RecognitionFailure?, generation: Int) {
        // Callback của phiên đã bị huỷ/thay không được ghi vào state hiện tại.
        guard generation == self.generation else {
            DebugLog.write("apple dropped stale callback")
            return
        }
        // Partial đến trễ có thể ngắn hơn: không được ghi đè bản dài hơn.
        if let text, !text.isEmpty, text.count >= latest.count {
            latest = text
            onPartial?(text)
        }
        if let failure {
            self.failure = failure
            finished = true
            resumeFinalWaiters()
            return
        }
        if isFinal {
            finished = true
            resumeFinalWaiters()
        }
    }

    /// Huỷ phiên hoặc "không có tiếng nói" không phải sự cố engine.
    private nonisolated static func classify(_ error: Error) -> RecognitionFailure {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            return .cancelledOrNoSpeech
        }
        if nsError.domain == "kAFAssistantErrorDomain", [203, 1110].contains(nsError.code) {
            return .cancelledOrNoSpeech
        }
        if error is CancellationError {
            return .cancelledOrNoSpeech
        }
        return .real
    }
}
