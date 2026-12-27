import AVFoundation
import Foundation
import Speech

/// Offline bằng Apple `SpeechAnalyzer` + `SpeechTranscriber` (thay thế
/// `SFSpeechRecognizer` cũ), mặc định locale tiếng Việt nếu máy ưu tiên vi.
/// Chỉ là lưới an toàn on-device khi mất mạng; không dùng từ vựng tuỳ chỉnh
/// (`SpeechTranscriber` không còn `contextualStrings` như bản cũ).
@MainActor
final class AppleSpeechEngine: TranscriptionEngine {
    let kind: EngineKind = .apple
    var onPartial: ((String) -> Void)?

    /// Lỗi đã phân loại: huỷ/không có tiếng nói thì coi như audio rỗng.
    private enum RecognitionFailure: Sendable {
        case cancelledOrNoSpeech
        case real
    }

    private let locale: Locale
    private var transcriber: SpeechTranscriber?
    private var analyzer: SpeechAnalyzer?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var latest = ""
    private var finished = false
    private var failure: RecognitionFailure?
    private var format: AVAudioFormat?
    /// Tăng mỗi phiên; callback của phiên cũ (đã huỷ/bị thay) bị bỏ qua.
    private var generation = 0
    /// Waiter đang chờ kết quả cuối; được đánh thức khi final/lỗi/huỷ (không polling).
    private var finalWaiters: [CheckedContinuation<Void, Never>] = []

    /// Ưu tiên locale tiếng Việt nếu nằm trong danh sách ngôn ngữ ưa thích của máy
    /// (nhiều máy dev để UI English nhưng vẫn nhập liệu tiếng Việt); fallback `vi_VN`.
    static let defaultLocale: Locale = resolveDefaultLocale(preferredLanguages: Locale.preferredLanguages)

    static func resolveDefaultLocale(preferredLanguages: [String]) -> Locale {
        if let vietnamese = preferredLanguages.first(where: { $0.lowercased().hasPrefix("vi") }) {
            return Locale(identifier: vietnamese)
        }
        return preferredLanguages.first.map(Locale.init(identifier:)) ?? Locale(identifier: "vi_VN")
    }

    /// Máy có nhận dạng on-device bằng SpeechAnalyzer không (hiển thị trạng thái
    /// trong Settings). Khác bản cũ, tính khả dụng là toàn cục chứ không theo locale.
    static func supportsOnDevice(locale: Locale) -> Bool {
        // `locale` giữ để không đổi call site; SpeechTranscriber.isAvailable là toàn cục.
        _ = locale
        return SpeechTranscriber.isAvailable
    }

    init(locale: Locale = AppleSpeechEngine.defaultLocale) {
        self.locale = locale
    }

    func begin(vocabulary: [String]) async throws {
        // Phiên trước (nếu còn) phải dừng trước khi mở phiên mới.
        stopSession()

        // Chưa xác định quyền thì xin quyền ngay và chờ kết quả thay vì báo lỗi tức thì.
        var authStatus = SFSpeechRecognizer.authorizationStatus()
        if authStatus == .notDetermined {
            authStatus = await withCheckedContinuation { (cont: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
                // Tránh treo vô hạn khi macOS không bật dialog quyền trên app LSUIElement.
                let wait = OnceResumeBox<SFSpeechRecognizerAuthorizationStatus>(cont)
                SFSpeechRecognizer.requestAuthorization { status in
                    wait.resume(with: status)
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
                    wait.resume(with: .notDetermined)
                }
            }
        }
        guard authStatus == .authorized else {
            DebugLog.write("apple begin speech auth=\(authStatus.rawValue)")
            throw DictationError.speechPermissionDenied
        }

        guard SpeechTranscriber.isAvailable else {
            DebugLog.write("apple begin SpeechTranscriber unavailable")
            throw DictationError.engineUnavailable(.apple)
        }
        let supportedLocale = await SpeechTranscriber.supportedLocale(equivalentTo: locale)
        guard supportedLocale != nil else {
            DebugLog.write("apple begin unsupported locale \(locale.identifier)")
            throw DictationError.engineUnavailable(.apple)
        }
        if !vocabulary.isEmpty {
            DebugLog.write("apple begin ignoring \(vocabulary.count) vocab terms (SpeechAnalyzer has no contextual strings)")
        }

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

        let transcriber = SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [.volatileResults],
            attributeOptions: []
        )
        self.transcriber = transcriber
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer

        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream(of: AnalyzerInput.self)
        inputContinuation = continuation

        let token = generation
        resultsTask = Task.detached { [weak self] in
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    let isFinal = result.isFinal
                    await MainActor.run { [weak self] in
                        self?.handle(text: text, isFinal: isFinal, failure: nil, generation: token)
                    }
                }
                await MainActor.run { [weak self] in
                    self?.handleStreamEnded(generation: token)
                }
            } catch {
                let failure = Self.classify(error)
                DebugLog.write("apple analyzer results error: \(error.localizedDescription)")
                await MainActor.run { [weak self] in
                    self?.handle(text: nil, isFinal: false, failure: failure, generation: token)
                }
            }
        }

        do {
            try await analyzer.start(inputSequence: stream)
        } catch {
            DebugLog.write("apple analyzer start failed: \(error.localizedDescription)")
            stopSession()
            throw DictationError.engineUnavailable(.apple)
        }
    }

    func append(_ samples: [Float]) async {
        guard let inputContinuation, let format, !samples.isEmpty,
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
        inputContinuation.yield(AnalyzerInput(buffer: buffer))
    }

    func end() async throws -> String {
        inputContinuation?.finish()
        inputContinuation = nil
        if let analyzer {
            do {
                try await analyzer.finalizeAndFinishThroughEndOfInput()
            } catch {
                DebugLog.write("apple analyzer finalize failed: \(error.localizedDescription)")
            }
        }
        if !finished {
            await waitForFinal()
        }
        // Bị huỷ (thả phím/đổi phiên) thì dừng ngay thay vì trả partial của lượt đã huỷ.
        if !finished, Task.isCancelled {
            stopSession()
            throw DictationError.cancelled
        }
        // Hết thời gian chờ hoặc lỗi nhận dạng: chốt phiên.
        stopSession()

        let text = latest.trimmingCharacters(in: .whitespacesAndNewlines)
        // Chưa có kết quả cuối thật: partial chỉ là dự phòng mang theo trong lỗi incomplete,
        // không trả như thành công để session còn thử engine khác trước khi dùng nó.
        if let failure {
            if !text.isEmpty {
                throw DictationError.incomplete(partial: text)
            }
            switch failure {
            case .cancelledOrNoSpeech:
                throw DictationError.emptyAudio
            case .real:
                throw DictationError.engineUnavailable(.apple)
            }
        }
        guard finished else {
            if !text.isEmpty {
                throw DictationError.incomplete(partial: text)
            }
            throw DictationError.emptyAudio
        }
        guard !text.isEmpty else {
            throw DictationError.emptyAudio
        }
        return text
    }

    func cancel() async {
        let analyzer = analyzer
        stopSession()
        await analyzer?.cancelAndFinishNow()
        latest = ""
        finished = false
        failure = nil
    }

    /// Dừng phiên hiện tại và vô hiệu hoá callback của phiên cũ.
    private func stopSession() {
        generation += 1
        inputContinuation?.finish()
        inputContinuation = nil
        resultsTask?.cancel()
        resultsTask = nil
        analyzer = nil
        transcriber = nil
        // Không để waiter treo khi phiên đã dừng.
        resumeFinalWaiters()
    }

    private func handle(text: String?, isFinal: Bool, failure: RecognitionFailure?, generation: Int) {
        // Callback của phiên đã bị huỷ/thay hoặc đã chốt cuối không được ghi đè state hiện tại.
        guard generation == self.generation, !finished else {
            DebugLog.write("apple dropped stale callback")
            return
        }
        // Partial đến trễ có thể ngắn hơn: không được ghi đè bản dài hơn.
        // Kết quả cuối (isFinal) luôn được nhận vô điều kiện: bản chốt của engine thắng partial.
        if let text, !text.isEmpty, isFinal || text.count >= latest.count {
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

// MARK: - Chờ kết quả cuối (extension để thân class dưới giới hạn lint)

private extension AppleSpeechEngine {
    /// Chờ kết quả cuối bằng continuation; trần 3s như polling trước đây để không bao giờ treo.
    func waitForFinal() async {
        if finished {
            return
        }
        let token = generation
        let timeoutTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(3))
            } catch {
                // Bị huỷ: đã có tín hiệu khác đánh thức waiter.
                return
            }
            guard let self, token == generation, !finished else { return }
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
    func resumeFinalWaiters() {
        guard !finalWaiters.isEmpty else { return }
        let waiters = finalWaiters
        finalWaiters.removeAll()
        for waiter in waiters {
            waiter.resume()
        }
    }

    /// Chuỗi kết quả kết thúc (finalize xong) mà chưa có isFinal: coi như đã chốt,
    /// để `end()` không phải chờ tới hết trần 3s.
    func handleStreamEnded(generation: Int) {
        guard generation == self.generation, !finished else {
            DebugLog.write("apple dropped stale stream-end")
            return
        }
        finished = true
        resumeFinalWaiters()
    }
}
