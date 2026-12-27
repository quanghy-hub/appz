import AppKit
import ApplicationServices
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
    static let maxPendingSamples = AudioPCM.sampleRate * 300
    /// Trần chờ startup ở lượt dừng: phải bao phủ ngân sách mở engine lớn nhất
    /// (Gemini chờ setup 10s) cộng đệm; quá hạn thì finish() tự chạy lại audio đã đệm.
    static let startupAwaitTimeout = Duration.seconds(11)
    /// Trần tổng cho lượt chốt: quá hạn thì huỷ session và báo lỗi xác định thay vì treo.
    static let finishDeadline = Duration.seconds(45)

    let preferences: DictationPreferences
    let recorder: any AudioRecording
    let overlay: any OverlayControlling
    let textInserter: any TextInserting
    let engineFactory: DictationSession.Factory
    let hasKey: (EngineKind) -> Bool
    let microphoneAuthorization: () -> MicrophoneAuthorization
    let requestMicrophonePermission: () async -> Bool
    let openMicrophoneSettings: () -> Void

    var session: DictationSession?
    /// Tăng ở mỗi begin()/end()/cancel(); task của lượt cũ không được sửa state/session nữa.
    var generation = 0
    var startupTask: Task<Void, Never>?
    var engineTask: Task<EngineKind, Error>?
    /// Task dán của nút tick đang bay: có handle để end()/cancel()/pause()/begin() huỷ và
    /// chặn dán muộn/cướp focus; `tickToken` tăng mỗi lần vô hiệu hoá.
    var tickTask: Task<Void, Never>?
    var tickToken = 0
    /// True khi tick paste đang bay (chưa có outcome từ `textInserter.insert`):
    /// nếu `end()`/`cancel()` huỷ tick trước lúc đó, phải vô hiệu hoá `tickBaseline` để không mất chữ.
    var tickPasteInFlight = false
    /// Việc dọn engine của cancel() đồng bộ: được await ở lượt mở session kế tiếp.
    var sessionCleanupTask: Task<Void, Never>?
    /// Engine + thời lượng thật chụp tại lúc pause (trước khi session bị huỷ) cho endWhilePaused.
    var pausedEngineKind: EngineKind?
    var pausedDuration: TimeInterval?
    var finishTask: Task<Void, Never>?
    /// Chuỗi append tuần tự: audio đã bắt phải tới engine đúng thứ tự, kể cả khi end() vừa chạy.
    var appendTask: Task<Void, Never>?
    /// Lỗi khởi động engine gắn với định danh `session`: báo đúng lỗi thật dù `end()` đã tăng `generation`.
    var startupError: (sessionID: ObjectIdentifier, error: Error)?
    /// Task dán lại của nút Paste trên popup kết quả (huỷ khi bắt đầu phiên mới hoặc bấm đúp).
    var retryPasteTask: Task<Void, Never>?
    var retryPasteToken = 0
    var pendingSamples: [Float] = []
    var ready = false
    /// Đo từ lúc end() dừng thu tới lúc chèn xong, để overlay báo độ trễ thật.
    var finishStart: ContinuousClock.Instant?
    /// Engine ứng cử của lượt hiện tại (để resume/chốt-khi-paused dùng lại không cần preferences).
    var currentCandidates: [EngineKind] = []
    var activeEngineKind: EngineKind?
    /// Tên engine của kết quả gần nhất (để nút Paste dán lại vẫn giữ đúng tiêu đề nếu thất bại).
    var lastResultEngine = ""
    /// Bundle ID của app đích lúc mở phiên thu (để chọn từ vựng và quy tắc dấu câu theo app).
    var currentTargetBundleID: String?
    /// Đang tạm dừng giữa lượt: session đã huỷ, chờ resume mở session mới (segment-restart).
    @Published var isPaused = false
    @Published var state: State = .idle

    init(
        preferences: DictationPreferences,
        recorder: any AudioRecording,
        overlay: any OverlayControlling,
        textInserter: any TextInserting,
        engineFactory: @escaping DictationSession.Factory,
        hasKey: @escaping (EngineKind) -> Bool,
        microphoneAuthorization: @escaping () -> MicrophoneAuthorization,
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
        // Nút trên HUD gọi ngược về controller; fake trong test không có UI nên mặc định bỏ qua.
        overlay.setControlActions(
            pause: { [weak self] in Task { @MainActor in await self?.togglePause() } },
            commit: { [weak self] in self?.commitCurrentText() },
            cancel: { [weak self] in self?.cancel() }
        )
        overlay.setPasteAction { [weak self] in self?.retryPaste() }
    }

    func toggle() {
        DebugLog.write("toggle state=\(state)")
        switch state {
        case .idle: begin()
        case .recording: end()
        case .processing: cancel()
        }
    }

    func begin() {
        guard state == .idle else { return }
        let candidates = preferences.resolvedOrder(hasKey: hasKey)
        DebugLog.write("begin candidates=\(candidates.map(\.rawValue))")
        guard !candidates.isEmpty else {
            overlay.showError(L10n.string("dictation.controller.noUsableEngine"))
            return
        }

        currentCandidates = candidates
        activeEngineKind = candidates.first
        startSession(candidates: candidates, resetOverlay: true)
    }

    /// Mở một session nhận diện mới cho lượt đang nghe (begin đầu lượt hoặc resume sau pause).
    /// `resetOverlay=false` khi resume: giữ nguyên prefix đã commit/timer tích lũy thay vì xoá model.
    func startSession(candidates: [EngineKind], resetOverlay: Bool) {
        generation &+= 1
        let token = generation
        invalidateTickTask()
        retryPasteToken &+= 1
        retryPasteTask?.cancel()
        retryPasteTask = nil
        pausedEngineKind = nil
        pausedDuration = nil
        finishTask?.cancel()
        finishTask = nil
        pendingSamples.removeAll(keepingCapacity: true)
        startupError = nil
        ready = false
        isPaused = false
        state = .recording
        activeEngineKind = candidates.first
        let frontmost = NSWorkspace.shared.frontmostApplication
        if let frontmost, frontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            currentTargetBundleID = frontmost.bundleIdentifier
        } else if resetOverlay {
            currentTargetBundleID = nil
        }
        overlay.setEngineName(candidates.first?.displayName ?? "")

        let session = DictationSession(
            candidates: candidates,
            autoFallback: preferences.autoFallback,
            factory: { [weak self] kind in self?.engineFactory(kind) }
        )
        session.onPartial = { [weak self, weak session] text in
            guard let self, let session else { return }
            // Partial của lượt cũ, đã chốt hoặc đang paused không được vẽ đè lên lượt mới.
            guard state == .recording, !isPaused, token == generation, self.session === session else { return }
            overlay.update(text: text)
        }
        self.session = session

        // Việc dọn engine của lượt huỷ trước phải xong mới mở engine mới (xác định, không chồng lớp).
        let cleanup = sessionCleanupTask
        sessionCleanupTask = nil
        startupTask = Task { [weak self] in
            guard let self else { return }
            await cleanup?.value
            await startAudio(for: session, engine: candidates.first?.displayName, token: token, resetOverlay: resetOverlay)
        }
    }

    /// Xin quyền, mở micro, rồi đẩy audio đã thu trong lúc chờ vào engine.
    private func startAudio(for session: DictationSession, engine: String?, token: Int, resetOverlay: Bool) async {
        DebugLog.write("mic auth=\(microphoneAuthorization())")
        guard await requestMicrophonePermission() else {
            let status = microphoneAuthorization()
            DebugLog.write("mic permission denied status=\(status)")
            guard isCurrent(token, session: session) else { return }
            if status == .undetermined {
                overlay.showError(L10n.string("dictation.controller.microphoneNotGranted"))
                openMicrophoneSettings()
            } else {
                overlay.showError(L10n.string("dictation.controller.microphoneDenied"))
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
            overlay.showError(L10n.format("dictation.controller.microphoneOpenFailedFormat", error.localizedDescription))
            abortStartup(token, session: session)
            return
        }
        // cancel()/end() có thể đã chạy trong lúc chờ quyền: không được để micro mở tiếp.
        guard isCurrent(token, session: session) else {
            DebugLog.write("startup superseded, stopping recorder")
            recorder.stop()
            return
        }
        if resetOverlay {
            overlay.showListening(engine: engine)
        } else {
            // Resume sau pause: panel/model đang giữ prefix đã commit, chỉ cập nhật nhãn engine.
            overlay.setEngineName(engine ?? "")
        }
        await startEngine(for: session, token: token)
    }

    private func startEngine(for session: DictationSession, token: Int) async {
        let contextualVocabulary = DictationAppContext.vocabulary(
            base: preferences.vocabulary,
            bundleID: currentTargetBundleID
        )
        let task = Task { try await session.start(vocabulary: contextualVocabulary) }
        engineTask = task
        do {
            let kind = try await task.value
            guard isCurrent(token, session: session) else { return }
            // Engine fallback có thể khác ứng cử đầu: nhãn HUD theo engine thật đang chạy.
            if activeEngineKind != kind {
                activeEngineKind = kind
                overlay.setEngineName(kind.displayName)
            }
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
                startupError = (ObjectIdentifier(session), error)
            }
            guard isCurrent(token, session: session) else { return }
            recorder.stop()
            overlay.showError(error.localizedDescription)
            abortStartup(token, session: session)
        }
    }

    func end() {
        guard state == .recording else { return }
        // Đang paused thì không còn engine để chốt: chèn thẳng prefix đã commit (nếu có).
        if isPaused {
            endWhilePaused()
            return
        }
        guard let session else { return }
        DebugLog.write("end samples ready=\(ready)")
        generation &+= 1
        let token = generation
        invalidateTickTask()
        let tail = recorder.stopAndDrain()
        if !tail.isEmpty {
            if ready {
                enqueue(tail, into: session)
            } else {
                buffer(tail)
            }
        }
        ready = false
        state = .processing
        finishStart = .now
        overlay.showProcessing()

        // Không huỷ startup/engineTask: finishTask chờ startup tới hạn startupAwaitTimeout
        // (≥ ngân sách setup lớn nhất) nên stop-during-startup chốt được audio đã đệm xác định
        // thay vì bị huỷ ngang rồi rơi vào đường chạy lại khó đoán.
        let startup = startupTask
        finishTask?.cancel()
        finishTask = Task { [weak self] in
            guard let self else { return }
            // Chờ phần khởi động đã lưu (có thể chưa có engine) rồi mới chốt audio;
            // chờ có trần để await nào không đáp ứng huỷ cũng không treo lượt chốt.
            await awaitStartup(startup)
            await finish(session: session, token: token)
        }
    }
}

extension DictationController {
    /// Nút Paste trên popup kết quả: ẩn popup để trả focus cho app đích rồi dán lại buffer hiện tại.
    func retryPaste() {
        guard state == .idle else { return }
        let text = overlay.currentText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let engineName = lastResultEngine
        retryPasteToken &+= 1
        let token = retryPasteToken
        retryPasteTask?.cancel()
        overlay.suspendForPaste()
        retryPasteTask = Task { @MainActor [weak self] in
            // Chờ nhịp ngắn để app đích kịp nhận lại key focus sau cú click nút Paste.
            try? await Task.sleep(for: .milliseconds(80))
            guard let self, token == retryPasteToken, !Task.isCancelled, state == .idle else { return }
            let outcome = await textInserter.insert(text)
            guard token == retryPasteToken, !Task.isCancelled, state == .idle else { return }
            retryPasteTask = nil
            DebugLog.write("retry paste outcome=\(outcome)")
            switch outcome {
            case .pasted:
                overlay.hide()
            case .copiedOnly, .unconfirmed:
                overlay.showResult(text, engine: engineName, pasted: false, latencyMilliseconds: nil, needsAccessibility: false)
            case .copiedOnlyNeedsAccessibility:
                overlay.showResult(text, engine: engineName, pasted: false, latencyMilliseconds: nil, needsAccessibility: true)
            case let .blocked(reason):
                overlay.showError(reason)
            }
        }
    }
}
