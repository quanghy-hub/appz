import Combine
import Foundation

/// Ghép thu âm → engine → polish → chèn. Tách khỏi UI để dễ test và thay engine.
@MainActor
final class DictationController {
    enum State: Equatable {
        case idle
        case recording
        case processing
    }

    /// Trần bộ nhớ cho audio chờ engine: khớp với DictationSession.maxSamples.
    private static let maxPendingSamples = AudioPCM.sampleRate * 300
    /// Trần chờ startup ở lượt dừng: quá hạn thì finish() tự chạy lại audio đã đệm.
    private static let startupAwaitTimeout = Duration.milliseconds(500)

    private let preferences: DictationPreferences
    private let recorder: any AudioRecording
    private let overlay: any OverlayControlling
    private let textInserter: any TextInserting
    private let engineFactory: DictationSession.Factory
    private let hasKey: (EngineKind) -> Bool
    private let microphoneAuthorization: () -> AudioRecorder.MicrophoneAuthorization
    private let requestMicrophonePermission: () async -> Bool
    private let openMicrophoneSettings: () -> Void

    private var session: DictationSession?
    /// Tăng ở mỗi begin()/end()/cancel(); task của lượt cũ không được sửa state/session nữa.
    private var generation = 0
    private var startupTask: Task<Void, Never>?
    private var engineTask: Task<EngineKind, Error>?
    private var finishTask: Task<Void, Never>?
    /// Chuỗi append tuần tự: audio đã bắt phải tới engine đúng thứ tự, kể cả khi end() vừa chạy.
    private var appendTask: Task<Void, Never>?
    /// Lỗi khởi động engine của lượt tương ứng: báo đúng lỗi thật thay vì emptyAudio giả.
    private var startupError: (token: Int, error: Error)?
    private var pendingSamples: [Float] = []
    private var ready = false
    /// Đo từ lúc end() dừng thu tới lúc chèn xong, để overlay báo độ trễ thật.
    private var finishStart: ContinuousClock.Instant?
    @Published private(set) var state: State = .idle

    init(
        preferences: DictationPreferences,
        recorder: any AudioRecording,
        overlay: any OverlayControlling,
        textInserter: any TextInserting,
        engineFactory: @escaping DictationSession.Factory,
        hasKey: @escaping (EngineKind) -> Bool,
        microphoneAuthorization: @escaping () -> AudioRecorder.MicrophoneAuthorization,
        requestMicrophonePermission: @escaping () async -> Bool,
        openMicrophoneSettings: @escaping () -> Void
    ) {
        self.preferences = preferences
        self.recorder = recorder
        self.overlay = overlay
        self.textInserter = textInserter
        self.engineFactory = engineFactory
        self.hasKey = hasKey
        self.microphoneAuthorization = microphoneAuthorization
        self.requestMicrophonePermission = requestMicrophonePermission
        self.openMicrophoneSettings = openMicrophoneSettings
        recorder.onSamples = { [weak self] samples in
            Task { @MainActor in self?.handle(samples) }
        }
    }

    func toggle() {
        DebugLog.write("toggle state=\(state)")
        switch state {
        case .idle: begin()
        case .recording: end()
        case .processing: break
        }
    }

    func begin() {
        guard state == .idle else { return }
        let candidates = preferences.resolvedOrder(hasKey: hasKey)
        DebugLog.write("begin candidates=\(candidates.map(\.rawValue))")
        guard !candidates.isEmpty else {
            overlay.showError("Chưa có engine nào dùng được. Thêm API key trong Settings.")
            return
        }

        generation &+= 1
        let token = generation
        finishTask?.cancel()
        finishTask = nil
        pendingSamples.removeAll(keepingCapacity: true)
        startupError = nil
        ready = false
        state = .recording

        let session = DictationSession(
            candidates: candidates,
            autoFallback: preferences.autoFallback,
            factory: { [weak self] kind in self?.engineFactory(kind) }
        )
        session.onPartial = { [weak self, weak session] text in
            guard let self, let session else { return }
            // Partial của lượt cũ hoặc đã chốt không được vẽ đè lên lượt mới.
            guard state == .recording, token == generation, self.session === session else { return }
            overlay.update(text: text)
        }
        self.session = session

        startupTask = Task { [weak self] in
            guard let self else { return }
            await startAudio(for: session, engine: candidates.first?.displayName, token: token)
        }
    }

    /// Xin quyền, mở micro, rồi đẩy audio đã thu trong lúc chờ vào engine.
    private func startAudio(for session: DictationSession, engine: String?, token: Int) async {
        DebugLog.write("mic auth=\(microphoneAuthorization())")
        guard await requestMicrophonePermission() else {
            let status = microphoneAuthorization()
            DebugLog.write("mic permission denied status=\(status)")
            guard isCurrent(token, session: session) else { return }
            if status == .undetermined {
                overlay.showError("Chưa cấp quyền Micro. Bật Dictation-Z trong System Settings → Privacy → Microphone.")
                openMicrophoneSettings()
            } else {
                overlay.showError("Quyền Micro bị từ chối. Bật lại trong System Settings → Privacy → Microphone.")
            }
            abortStartup(token, session: session)
            return
        }
        guard isCurrent(token, session: session) else { return }

        do {
            try recorder.start()
        } catch {
            DebugLog.write("recorder failed \(error.localizedDescription)")
            guard isCurrent(token, session: session) else {
                recorder.stop()
                return
            }
            overlay.showError("Không mở được micro: \(error.localizedDescription)")
            abortStartup(token, session: session)
            return
        }
        // cancel()/end() có thể đã chạy trong lúc chờ quyền: không được để micro mở tiếp.
        guard isCurrent(token, session: session) else {
            DebugLog.write("startup superseded, stopping recorder")
            recorder.stop()
            return
        }
        overlay.showListening(engine: engine)
        await startEngine(for: session, token: token)
    }

    private func startEngine(for session: DictationSession, token: Int) async {
        let task = Task { try await session.start(vocabulary: preferences.vocabulary) }
        engineTask = task
        do {
            let kind = try await task.value
            guard isCurrent(token, session: session) else { return }
            // Đẩy audio đã đệm xong mới bật ready, để chunk live không vượt qua audio cũ.
            while !pendingSamples.isEmpty, isCurrent(token, session: session) {
                await flushPending(into: session)
            }
            guard isCurrent(token, session: session) else { return }
            ready = true
            DebugLog.write("engine ready \(kind.rawValue)")
        } catch {
            DebugLog.write("engine start failed \(error.localizedDescription)")
            // Lưu lỗi theo token: end() có thể đã huỷ task này và finish() cần báo đúng nguyên nhân.
            let isCancellation = error is CancellationError || (error as? DictationError) == .cancelled
            if !isCancellation {
                startupError = (token, error)
            }
            guard isCurrent(token, session: session) else { return }
            recorder.stop()
            overlay.showError(error.localizedDescription)
            abortStartup(token, session: session)
        }
    }

    func end() {
        guard state == .recording, let session else { return }
        DebugLog.write("end samples ready=\(ready)")
        generation &+= 1
        let token = generation
        recorder.stop()
        ready = false
        state = .processing
        finishStart = .now
        overlay.showProcessing()

        let startup = startupTask
        startup?.cancel()
        engineTask?.cancel()
        finishTask?.cancel()
        finishTask = Task { [weak self] in
            guard let self else { return }
            // Chờ phần khởi động đã lưu (có thể chưa có engine) rồi mới chốt audio;
            // chờ có trần để await nào không đáp ứng huỷ cũng không treo lượt chốt.
            await awaitStartup(startup)
            await finish(session: session, token: token)
        }
    }

    func cancel() {
        guard state != .idle else { return }
        DebugLog.write("cancel state=\(state)")
        generation &+= 1
        let active = session
        startupTask?.cancel()
        engineTask?.cancel()
        finishTask?.cancel()
        appendTask?.cancel()
        startupTask = nil
        engineTask = nil
        finishTask = nil
        appendTask = nil
        session = nil
        recorder.stop()
        ready = false
        finishStart = nil
        pendingSamples.removeAll(keepingCapacity: false)
        state = .idle
        overlay.hide()
        Task { await active?.cancel() }
    }
}

/// Chốt lượt thu và chèn kết quả; tách khỏi thân class cho gọn.
private extension DictationController {
    /// Chạy đua startup với trần: bên nào xong trước thắng, startup treo không treo lượt chốt.
    func awaitStartup(_ startup: Task<Void, Never>?) async {
        guard let startup else { return }
        let box = OnceResumeBox()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            box.store(continuation)
            Task { await startup.value; box.resume() }
            Task { try? await Task.sleep(for: Self.startupAwaitTimeout); box.resume() }
        }
    }

    func finish(session: DictationSession, token: Int) async {
        guard isProcessing(token, session: session) else { return }
        // Audio đã bắt phải tới engine trước khi chốt; nếu không sẽ mất chunk cuối.
        await drainAppends()
        await flushPending(into: session)
        guard isProcessing(token, session: session) else { return }
        do {
            // Engine không mở được thì báo lỗi khởi động thật, đừng để session.finish()
            // biến nó thành "không nghe thấy giọng nói".
            if let startupError, startupError.token == token {
                throw startupError.error
            }
            let result = try await session.finish()
            await deliver(result, token: token, session: session)
        } catch DictationError.cancelled {
            DebugLog.write("finish cancelled")
        } catch DictationError.emptyAudio {
            guard isProcessing(token, session: session) else { return }
            DebugLog.write("finish empty audio")
            overlay.showError("Không nghe thấy giọng nói")
        } catch {
            guard isProcessing(token, session: session) else { return }
            DebugLog.write("finish failed \(error.localizedDescription)")
            overlay.showError(error.localizedDescription)
        }
        finishIdle(token, session: session)
    }

    /// Làm sạch rồi chèn transcript; rỗng thì báo lỗi thay vì copy chuỗi trống.
    func deliver(_ result: DictationResult, token: Int, session: DictationSession) async {
        DebugLog.write("finish engine=\(result.engine.rawValue) textLen=\(result.text.count)")
        let cleaned = TranscriptPolisher.clean(
            result.text,
            vocabulary: preferences.vocabulary,
            replacements: preferences.replacements
        )
        guard isProcessing(token, session: session) else { return }
        guard !cleaned.isEmpty else {
            DebugLog.write("finish empty transcript")
            overlay.showError("Không nhận được nội dung")
            return
        }
        let outcome = await textInserter.insert(cleaned)
        guard isProcessing(token, session: session) else { return }
        let latency = latencyMilliseconds
        DebugLog.write("insert outcome=\(outcome) latencyMs=\(latency ?? -1)")
        switch outcome {
        case .pasted:
            overlay.showResult(
                cleaned,
                engine: result.engine.displayName,
                pasted: true,
                latencyMilliseconds: latency,
                needsAccessibility: false
            )
        case .copiedOnly:
            overlay.showResult(
                cleaned,
                engine: result.engine.displayName,
                pasted: false,
                latencyMilliseconds: latency,
                needsAccessibility: false
            )
        case .copiedOnlyNeedsAccessibility:
            overlay.showResult(
                cleaned,
                engine: result.engine.displayName,
                pasted: false,
                latencyMilliseconds: latency,
                needsAccessibility: true
            )
        case let .blocked(reason):
            overlay.showError(reason)
        }
    }

    /// Mili-giây từ lúc end() dừng thu tới lúc chèn xong; nil khi chưa đo được.
    var latencyMilliseconds: Int? {
        guard let finishStart else { return nil }
        return Int(finishStart.duration(to: .now) / .milliseconds(1))
    }
}

/// Xử lý audio và vòng đời kết thúc; tách khỏi thân class cho gọn.
private extension DictationController {
    private func handle(_ samples: [Float]) {
        guard state == .recording else { return }
        if ready, let session {
            enqueue(samples, into: session)
        } else {
            buffer(samples)
        }
    }

    /// Nối vào chuỗi append cũ để không có chunk nào vượt mặt chunk trước.
    /// Không kiểm tra generation: audio đã bắt trong lượt này vẫn phải tới engine
    /// dù end() vừa tăng generation (nếu không sẽ cụt chữ cuối).
    private func enqueue(_ samples: [Float], into session: DictationSession) {
        let previous = appendTask
        appendTask = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled, self.session === session else { return }
            await session.append(samples)
        }
    }

    private func drainAppends() async {
        let task = appendTask
        await task?.value
        if appendTask != nil {
            appendTask = nil
        }
    }

    /// Đệm audio trong lúc chờ engine, có trần để không phình bộ nhớ.
    private func buffer(_ samples: [Float]) {
        let room = Self.maxPendingSamples - pendingSamples.count
        guard room > 0 else { return }
        if samples.count > room {
            pendingSamples.append(contentsOf: samples.prefix(room))
        } else {
            pendingSamples.append(contentsOf: samples)
        }
    }

    /// Xoá đệm trước khi await để không append trùng khi hai nhánh cùng gọi.
    private func flushPending(into session: DictationSession) async {
        guard !pendingSamples.isEmpty else { return }
        let samples = pendingSamples
        pendingSamples.removeAll(keepingCapacity: true)
        await session.append(samples)
    }

    private func isCurrent(_ token: Int, session: DictationSession) -> Bool {
        state == .recording && token == generation && self.session === session
    }

    private func isProcessing(_ token: Int, session: DictationSession) -> Bool {
        state == .processing && token == generation && self.session === session
    }

    /// Trả về idle sau lỗi/không có nội dung, chỉ khi lượt này còn là lượt hiện tại.
    private func finishIdle(_ token: Int, session: DictationSession) {
        guard isProcessing(token, session: session) else { return }
        engineTask = nil
        startupTask = nil
        appendTask = nil
        startupError = nil
        self.session = nil
        ready = false
        finishStart = nil
        pendingSamples.removeAll(keepingCapacity: true)
        state = .idle
    }

    private func abortStartup(_ token: Int, session: DictationSession) {
        guard isCurrent(token, session: session) else { return }
        self.session = nil
        startupTask = nil
        engineTask = nil
        startupError = nil
        ready = false
        finishStart = nil
        pendingSamples.removeAll(keepingCapacity: false)
        state = .idle
    }
}
