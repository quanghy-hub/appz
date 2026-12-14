import Foundation

/// Một lượt dictation đã hoàn tất.
struct DictationResult: Sendable, Equatable {
    var text: String
    var engine: EngineKind
    var duration: TimeInterval
    /// Audio vượt trần 5 phút nên phần cuối đã bị bỏ.
    var isTruncated: Bool = false
}

/// Chọn engine theo thứ tự ưu tiên, tự tụt hạng khi engine lỗi.
/// Giữ toàn bộ audio để có thể chạy lại bằng engine kế tiếp (Groq/Apple cần cả câu).
@MainActor
final class DictationSession {
    typealias Factory = @MainActor (EngineKind) -> TranscriptionEngine?

    /// Trần bộ nhớ cho một lượt: 5 phút audio 16 kHz là quá đủ cho một câu dictation.
    static let maxSamples = AudioPCM.sampleRate * 300

    /// Kích thước chunk khi chạy lại audio đã thu: tránh append một cục hàng triệu mẫu.
    private static let replayChunk = 1600

    var onPartial: ((String) -> Void)?
    private(set) var activeEngine: EngineKind?
    private(set) var recordedSamples: [Float] = []

    private let candidates: [EngineKind]
    private let factory: Factory
    private let autoFallback: Bool
    private let minDuration: TimeInterval
    private var engine: TranscriptionEngine?
    private var vocabulary: [String] = []
    private var failures: [String] = []
    /// Lỗi của từng lần thử trong lượt, để giữ nguyên emptyAudio thay vì bọc lại.
    private var attemptErrors: [Error] = []
    /// Đã bỏ bớt audio vì chạm trần 5 phút.
    private var isTruncated = false
    /// Đã finish/cancel: không nhận thêm audio để không phình bộ nhớ.
    private var isClosed = false
    /// Tăng ở mỗi start()/finish()/cancel() để task của lượt cũ không ghi đè lượt mới.
    private var generation = 0

    init(
        candidates: [EngineKind],
        autoFallback: Bool = true,
        minDuration: TimeInterval = 0.3,
        factory: @escaping Factory
    ) {
        self.candidates = candidates
        self.autoFallback = autoFallback
        self.minDuration = minDuration
        self.factory = factory
    }

    /// Độ dài audio thật đã thu, không tính thời gian chờ engine.
    var duration: TimeInterval {
        Double(recordedSamples.count) / Double(AudioPCM.sampleRate)
    }

    /// Mở engine đầu tiên dùng được. Trả về engine đang nghe.
    @discardableResult
    func start(vocabulary: [String]) async throws -> EngineKind {
        recordedSamples.removeAll(keepingCapacity: true)
        failures.removeAll()
        attemptErrors.removeAll()
        isTruncated = false
        isClosed = false
        generation &+= 1
        let token = generation
        self.vocabulary = vocabulary

        // autoFallback = false: chỉ mở engine đầu tiên, không tụt hạng sang engine khác.
        let order = autoFallback ? candidates : Array(candidates.prefix(1))
        for kind in order {
            // Huỷ (Task bị cancel) là kết thúc cả lượt: truyền thẳng như cancellation,
            // không biến thành nil để thử engine kế tiếp.
            try Task.checkCancellation()
            guard token == generation else { throw DictationError.cancelled }
            guard let candidate = factory(kind) else {
                DebugLog.write("session skip \(kind.rawValue): no key")
                failures.append(L10n.format("dictation.session.initializationFailedFormat", kind.displayName))
                continue
            }
            candidate.onPartial = { [weak self] text in
                self?.deliverPartial(text, token: token)
            }
            let opened = try await open(candidate, kind: kind, token: token)
            guard token == generation else { throw DictationError.cancelled }
            if opened != nil {
                return kind
            }
        }
        throw DictationError.noEngineSucceeded(failures)
    }

    func append(_ samples: [Float]) async {
        let room = Self.maxSamples - recordedSamples.count
        guard !isClosed, room > 0 else {
            if !isClosed, !samples.isEmpty {
                markTruncated(dropped: samples.count)
            }
            return
        }
        let chunk = samples.count > room ? Array(samples.prefix(room)) : samples
        if chunk.count < samples.count {
            markTruncated(dropped: samples.count - chunk.count)
        }
        recordedSamples.append(contentsOf: chunk)
        await engine?.append(chunk)
    }

    func finish() async throws -> DictationResult {
        isClosed = true
        generation &+= 1
        let token = generation
        let length = duration
        let active = engine
        let kind = activeEngine

        // Cổng tiếng nói dùng RMS cửa sổ ngắn (100ms) thay vì toàn đoạn: câu nhỏ trong đoạn
        // thu dài phần lớn im lặng không bị loãng thành im lặng.
        guard length >= minDuration, AudioPCM.hasSpeech(recordedSamples) else {
            engine = nil
            activeEngine = nil
            await active?.cancel()
            throw DictationError.emptyAudio
        }

        // Partial một phần mang theo trong lỗi incomplete của engine đang nghe.
        var carriedPartial: (text: String, kind: EngineKind)?
        if let active, let kind {
            var text: String?
            do {
                text = try await active.end()
            } catch {
                DebugLog.write("session end failed \(kind.rawValue): \(error.localizedDescription)")
                failures.append("\(kind.displayName): \(error.localizedDescription)")
                attemptErrors.append(error)
                if let partial = (error as? DictationError)?.incompletePartial {
                    carriedPartial = (partial, kind)
                }
                await active.cancel()
                engine = nil
                activeEngine = nil
                guard token == generation else { throw DictationError.cancelled }
                guard autoFallback else {
                    // Không thử engine khác được: dùng partial dự phòng thay vì ném mất chữ.
                    if let carriedPartial {
                        return succeeded(carriedPartial.text, kind: carriedPartial.kind, duration: length)
                    }
                    throw error
                }
            }
            if let text {
                guard token == generation else { throw DictationError.cancelled }
                engine = nil
                activeEngine = nil
                return succeeded(text, kind: kind, duration: length)
            }
        }

        // Chưa kịp mở engine (end() tới trước khi engine sẵn sàng): chạy lại audio đã thu.
        guard token == generation else { throw DictationError.cancelled }
        do {
            return try await retryRemaining(after: kind, duration: length, token: token)
        } catch {
            // Chỉ khi không engine nào thành công mới dùng partial của engine đầu làm kết quả;
            // cancellation vẫn truyền thẳng, không biến thành công giả.
            let isCancellation = error is CancellationError || (error as? DictationError) == .cancelled
            if let carriedPartial, token == generation, !isCancellation {
                DebugLog.write("session using carried partial from \(carriedPartial.kind.rawValue)")
                return succeeded(carriedPartial.text, kind: carriedPartial.kind, duration: length)
            }
            throw error
        }
    }

    /// Vô hiệu hoá phiên đồng bộ (tăng generation ngay): caller đồng bộ (HUD pause/cancel)
    /// gọi được để task cũ không ghi tiếp, rồi await/đợi việc dọn engine đã lấy ra.
    @discardableResult
    func invalidate() -> TranscriptionEngine? {
        isClosed = true
        generation &+= 1
        let active = engine
        engine = nil
        activeEngine = nil
        recordedSamples.removeAll(keepingCapacity: false)
        return active
    }

    func cancel() async {
        let active = invalidate()
        await active?.cancel()
    }

    /// Chạy lại toàn bộ audio đã thu bằng các engine còn lại.
    private func retryRemaining(
        after failed: EngineKind?,
        duration: TimeInterval,
        token: Int
    ) async throws -> DictationResult {
        guard !recordedSamples.isEmpty else { throw DictationError.emptyAudio }
        let first = failed.flatMap { candidates.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        // autoFallback = false: chỉ dùng engine đầu tiên và không thử lại engine vừa lỗi.
        let order: [EngineKind] = if autoFallback {
            Array(candidates.dropFirst(first))
        } else {
            failed == nil ? Array(candidates.prefix(1)) : []
        }
        // Chụp lại audio một lần: finish() đã đóng phiên nên không có ai ghi thêm.
        let samples = recordedSamples

        // Partial dự phòng đầu tiên mang theo từ các lần thử incomplete trong vòng lặp này.
        var carriedPartial: (text: String, kind: EngineKind)?
        for kind in order {
            try Task.checkCancellation()
            guard token == generation else { throw DictationError.cancelled }
            guard let candidate = factory(kind) else {
                // Thiếu key/factory là một lần thử thất bại được ghi nhận, không âm thầm bỏ qua.
                DebugLog.write("session retry skip \(kind.rawValue): no engine")
                failures.append(L10n.format("dictation.session.initializationFailedFormat", kind.displayName))
                continue
            }

            candidate.onPartial = { [weak self] text in
                self?.deliverPartial(text, token: token)
            }
            // Giữ engine ở trạng thái active ngay từ đầu để cancel() huỷ được cả lúc đang begin.
            engine = candidate
            activeEngine = kind

            let opened = try await open(candidate, kind: kind, token: token)
            guard token == generation else { throw DictationError.cancelled }
            guard opened != nil else {
                // Begin lỗi: trả engine về nil để cancel()/finish() không dùng engine chết.
                engine = nil
                activeEngine = nil
                continue
            }

            // Replay từng chunk 1600 mẫu, nhường lượt giữa các chunk để cancel() chen vào
            // và để UI không bị treo khi phải đẩy tới 4.8M mẫu.
            try await replay(samples, into: candidate, token: token)

            let text: String
            do {
                text = try await candidate.end()
            } catch {
                DebugLog.write("session retry failed \(kind.rawValue): \(error.localizedDescription)")
                failures.append("\(kind.displayName): \(error.localizedDescription)")
                attemptErrors.append(error)
                if carriedPartial == nil, let partial = (error as? DictationError)?.incompletePartial {
                    carriedPartial = (partial, kind)
                }
                await candidate.cancel()
                engine = nil
                activeEngine = nil
                // Cancellation kết thúc cả lượt ngay, không thử engine kế tiếp.
                if error is CancellationError || (error as? DictationError) == .cancelled {
                    throw DictationError.cancelled
                }
                continue
            }
            guard token == generation else { throw DictationError.cancelled }
            engine = nil
            activeEngine = nil
            return succeeded(text, kind: kind, duration: duration)
        }
        // Không engine nào thành công: partial dự phòng (nếu có) thắng lỗi tổng hợp.
        if let carriedPartial, token == generation {
            DebugLog.write("session using carried partial from \(carriedPartial.kind.rawValue)")
            return succeeded(carriedPartial.text, kind: carriedPartial.kind, duration: duration)
        }
        // Mọi lần thử đều chỉ ra emptyAudio: giữ nguyên lỗi đó thay vì bọc thành noEngineSucceeded.
        if !attemptErrors.isEmpty, attemptErrors.allSatisfy({ ($0 as? DictationError) == .emptyAudio }) {
            throw DictationError.emptyAudio
        }
        throw DictationError.noEngineSucceeded(failures)
    }

    /// Chốt một lượt thành công và giải phóng audio đã thu (tới 4.8M mẫu).
    private func succeeded(_ text: String, kind: EngineKind, duration: TimeInterval) -> DictationResult {
        let result = DictationResult(
            text: text,
            engine: kind,
            duration: duration,
            isTruncated: isTruncated
        )
        recordedSamples.removeAll(keepingCapacity: false)
        return result
    }

    /// Đẩy lại audio đã thu theo từng chunk 1600 mẫu, nhường lượt giữa các chunk.
    private func replay(_ samples: [Float], into candidate: TranscriptionEngine, token: Int) async throws {
        var index = 0
        while index < samples.count {
            try Task.checkCancellation()
            guard token == generation else {
                await candidate.cancel()
                engine = nil
                activeEngine = nil
                throw DictationError.cancelled
            }
            let end = min(index + Self.replayChunk, samples.count)
            await candidate.append(Array(samples[index ..< end]))
            index = end
            await Task.yield()
        }
    }

    /// Ghi nhận việc bỏ audio vì chạm trần; chỉ log lần đầu để không spam.
    private func markTruncated(dropped: Int) {
        guard !isTruncated else { return }
        isTruncated = true
        DebugLog.write("session truncate at \(Self.maxSamples) samples: dropped \(dropped)")
    }

    /// Chỉ giao partial của đúng lượt còn mở: partial tới muộn không vẽ sang lượt mới.
    private func deliverPartial(_ text: String, token: Int) {
        guard !isClosed, token == generation else { return }
        onPartial?(text)
    }

    /// Begin bằng vocabulary của lượt này; trả về engine khi mở xong, nil khi lỗi thường.
    /// Cancellation truyền thẳng như cancellation thay vì nil để caller thử engine kế tiếp.
    private func open(_ candidate: TranscriptionEngine, kind: EngineKind, token: Int) async throws -> EngineKind? {
        try Task.checkCancellation()
        do {
            try await candidate.begin(vocabulary: vocabulary)
        } catch {
            if error is CancellationError || (error as? DictationError) == .cancelled {
                throw error
            }
            DebugLog.write("session begin failed \(kind.rawValue): \(error.localizedDescription)")
            failures.append("\(kind.displayName): \(error.localizedDescription)")
            await candidate.cancel()
            return nil
        }
        try Task.checkCancellation()
        guard token == generation else {
            await candidate.cancel()
            return nil
        }
        DebugLog.write("session started \(kind.rawValue)")
        engine = candidate
        activeEngine = kind
        return kind
    }
}
