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
    private static let maxPendingSamples = AudioPCM.sampleRate * 300
    /// Trần chờ startup ở lượt dừng: phải bao phủ ngân sách mở engine lớn nhất
    /// (Gemini chờ setup 10s) cộng đệm; quá hạn thì finish() tự chạy lại audio đã đệm.
    private static let startupAwaitTimeout = Duration.seconds(11)
    /// Trần tổng cho lượt chốt: quá hạn thì huỷ session và báo lỗi xác định thay vì treo.
    static let finishDeadline = Duration.seconds(45)

    private let preferences: DictationPreferences
    private let recorder: any AudioRecording
    private let overlay: any OverlayControlling
    private let textInserter: any TextInserting
    private let engineFactory: DictationSession.Factory
    private let hasKey: (EngineKind) -> Bool
    private let microphoneAuthorization: () -> MicrophoneAuthorization
    private let requestMicrophonePermission: () async -> Bool
    private let openMicrophoneSettings: () -> Void

    private var session: DictationSession?
    /// Tăng ở mỗi begin()/end()/cancel(); task của lượt cũ không được sửa state/session nữa.
    private var generation = 0
    private var startupTask: Task<Void, Never>?
    private var engineTask: Task<EngineKind, Error>?
    /// Task dán của nút tick đang bay: có handle để end()/cancel()/pause()/begin() huỷ và
    /// chặn dán muộn/cướp focus; `tickToken` tăng mỗi lần vô hiệu hoá.
    private var tickTask: Task<Void, Never>?
    private var tickToken = 0
    /// Việc dọn engine của cancel() đồng bộ: được await ở lượt mở session kế tiếp.
    private var sessionCleanupTask: Task<Void, Never>?
    /// Engine + thời lượng thật chụp tại lúc pause (trước khi session bị huỷ) cho endWhilePaused.
    private var pausedEngineKind: EngineKind?
    private var pausedDuration: TimeInterval?
    private var finishTask: Task<Void, Never>?
    /// Chuỗi append tuần tự: audio đã bắt phải tới engine đúng thứ tự, kể cả khi end() vừa chạy.
    private var appendTask: Task<Void, Never>?
    /// Lỗi khởi động engine của lượt tương ứng: báo đúng lỗi thật thay vì emptyAudio giả.
    private var startupError: (token: Int, error: Error)?
    private var pendingSamples: [Float] = []
    private var ready = false
    /// Đo từ lúc end() dừng thu tới lúc chèn xong, để overlay báo độ trễ thật.
    private var finishStart: ContinuousClock.Instant?
    /// Engine ứng cử của lượt hiện tại (để resume/chốt-khi-paused dùng lại không cần preferences).
    private var currentCandidates: [EngineKind] = []
    private var activeEngineKind: EngineKind?
    /// Đang tạm dừng giữa lượt: session đã huỷ, chờ resume mở session mới (segment-restart).
    @Published private(set) var isPaused = false
    @Published private(set) var state: State = .idle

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
    private func startSession(candidates: [EngineKind], resetOverlay: Bool) {
        generation &+= 1
        let token = generation
        invalidateTickTask()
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
        let task = Task { try await session.start(vocabulary: preferences.vocabulary) }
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
                startupError = (token, error)
            }
            guard isCurrent(token, session: session) else { return }
            recorder.stop()
            overlay.showError(error.localizedDescription)
            abortStartup(token, session: session)
        }
    }

    /// Nút tạm dừng trên HUD: đang nghe thì pause, đang paused thì resume.
    func togglePause() async {
        if isPaused {
            resumeRecording()
        } else {
            await pauseRecording()
        }
    }

    /// Pause kiểu segment-restart: chốt chữ đang hiển thị trong model, huỷ session hiện tại
    /// mà không chèn chữ, dừng micro và đóng băng đồng hồ. Session đã huỷ được giữ làm mốc
    /// token để chốt-khi-paused/cancel vẫn đi qua đường cũ; resume thay bằng session mới.
    private func pauseRecording() async {
        guard state == .recording, !isPaused, let activeSession = session else { return }
        DebugLog.write("pause")
        // Chụp engine/thời lượng thật trước khi huỷ session để endWhilePaused dùng đúng hai giá trị này.
        pausedEngineKind = activeSession.activeEngine ?? activeEngineKind
        pausedDuration = activeSession.duration
        overlay.commitCurrentText()
        isPaused = true
        overlay.setPaused(true)
        generation &+= 1
        invalidateTickTask()
        startupTask?.cancel()
        startupTask = nil
        engineTask?.cancel()
        engineTask = nil
        appendTask?.cancel()
        appendTask = nil
        ready = false
        pendingSamples.removeAll(keepingCapacity: false)
        recorder.stop()
        overlay.setMicLevel(0)
        // Await đồng bộ việc huỷ session (tăng generation của session) thay vì fire-and-forget.
        await activeSession.cancel()
    }

    /// Resume: bỏ mốc commit trong model rồi mở session/micro mới; partial mới nối sau prefix.
    private func resumeRecording() {
        guard state == .recording, isPaused else { return }
        DebugLog.write("resume")
        isPaused = false
        overlay.setPaused(false)
        overlay.beginNewSegment()
        startSession(candidates: currentCandidates, resetOverlay: false)
    }

    /// App đích có cửa sổ đang focused thật hay chưa: chỉ khi có thì ⌘V mới tới đúng chỗ.
    private func hasFocusedWindow(pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value)
        return result == .success && value != nil
    }

    /// Nút tick trên HUD: dán chữ đang hiển thị (kể cả đã sửa tay) vào app đích ngay,
    /// xoá HUD để nghe tiếp câu mới (đang paused thì resume nghe lại).
    func commitCurrentText() {
        guard state == .recording else { return }
        let wasPaused = isPaused
        let snapshot = overlay.currentText
        let cleaned = TranscriptPolisher.clean(
            snapshot,
            vocabulary: preferences.vocabulary,
            replacements: preferences.replacements
        )
        DebugLog.write("tick insert paused=\(wasPaused) len=\(cleaned.count)")
        overlay.resetAfterTickInsert()
        guard !cleaned.isEmpty else {
            if wasPaused { resumeRecording() }
            return
        }
        // Panel vừa là key window khi click ✓: ẩn nó đi để ⌘V tới app đích, khôi phục sau khi dán.
        overlay.suspendForPaste()
        // Task dán có handle + token: end()/cancel()/pause()/begin() huỷ và chặn tick cũ
        // dán muộn hoặc giành focus; tick mới thay thế cũng qua cùng cơ chế này.
        tickToken &+= 1
        let token = tickToken
        let tickSession = session
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            guard let self else { return }
            // Chờ app đích frontmost và có focused window thật (panel đã orderOut):
            // Cmd+V (fire-and-forget) chỉ có ý nghĩa khi WindowServer đã trả focus
            // về một cửa sổ đích cụ thể, không chỉ frontmost app.
            var polls = 0
            var ready = false
            var focusedWindow = false
            let ownPid = ProcessInfo.processInfo.processIdentifier
            for _ in 0..<100 {
                guard isCurrentTick(token) else {
                    abortStaleTick(token: token, fromSession: tickSession, snapshot: snapshot)
                    return
                }
                polls += 1
                if let frontmost = NSWorkspace.shared.frontmostApplication,
                   frontmost.processIdentifier != ownPid {
                    focusedWindow = hasFocusedWindow(pid: frontmost.processIdentifier)
                    if focusedWindow {
                        ready = true
                        break
                    }
                } else {
                    focusedWindow = false
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
            DebugLog.write("[dictation] tick: frontmost=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?") focusedWindow=\(focusedWindow) polls=\(polls)")
            guard isCurrentTick(token) else {
                abortStaleTick(token: token, fromSession: tickSession, snapshot: snapshot)
                return
            }
            guard ready else {
                DebugLog.write("[dictation] tick insert uncertain: no focused window, restored")
                overlay.resumeAfterPaste()
                overlay.invalidateTickBaseline()
                overlay.restoreTextIfEmpty(snapshot)
                if wasPaused { resumeRecording() }
                return
            }
            let outcome = await textInserter.insert(cleaned)
            // insert() trả ngay sau khi post ⌘V: giữ panel suspended thêm 700ms để
            // app đích kịp tiêu thụ sự kiện trước khi makeKey() giành lại focus.
            try? await Task.sleep(for: .milliseconds(700))
            let current = isCurrentTick(token)
            let supersededByNewerTick = tickTask != nil && !current
            // Tick cũ (đã bị end/cancel/pause vô hiệu hoá) không được giành focus bằng makeKey.
            if current {
                overlay.resumeAfterPaste()
            }
            DebugLog.write("tick insert outcome=\(outcome)")
            // Mốc tick chỉ giữ sau outcome thuộc nhóm đã dán (.pasted) hoặc đã nằm trên clipboard
            // để dán tay (.unconfirmed: không khôi phục snapshot, không vô hiệu hoá mốc).
            // Outcome khác giữ nguyên đường khôi phục + vô hiệu hoá như trước.
            if !supersededByNewerTick {
                if outcome == .unconfirmed {
                    DebugLog.write("[dictation] tick unconfirmed -> clipboard kept")
                } else if outcome != .pasted {
                    overlay.invalidateTickBaseline()
                    overlay.restoreTextIfEmpty(snapshot)
                }
            }
            if current, wasPaused, state == .recording, isPaused {
                resumeRecording()
            }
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
        recorder.stop()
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

    /// Chốt lượt khi đang paused: final segment rỗng nên kết quả là prefix đã commit
    /// (hoặc toàn bộ buffer đã sửa nếu user đã sửa tay), vẫn qua polish + inserter như thường.
    private func endWhilePaused() {
        guard let session else { return }
        // Engine/thời lượng thật đã chụp lúc pause; ứng cử đầu chỉ là lưới cuối khi chưa từng pause đúng cách.
        guard let engine = pausedEngineKind ?? activeEngineKind ?? currentCandidates.first else {
            overlay.showError(L10n.string("dictation.controller.noUsableEngine"))
            return
        }
        DebugLog.write("end while paused")
        generation &+= 1
        let token = generation
        recorder.stop()
        ready = false
        state = .processing
        finishStart = .now
        overlay.showProcessing()
        let duration = pausedDuration ?? session.duration
        finishTask?.cancel()
        finishTask = Task { [weak self] in
            guard let self else { return }
            let result = DictationResult(text: "", engine: engine, duration: duration)
            await deliver(result, token: token, session: session)
            finishIdle(token, session: session)
        }
    }

    func cancel() {
        guard state != .idle else { return }
        DebugLog.write("cancel state=\(state)")
        generation &+= 1
        invalidateTickTask()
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
        // Vô hiệu hoá session đồng bộ ngay (tăng generation của session); việc dọn transport
        // của engine được theo dõi trong sessionCleanupTask và await ở lượt mở session kế tiếp.
        let engineToCancel = active?.invalidate()
        if let engineToCancel {
            let previousCleanup = sessionCleanupTask
            sessionCleanupTask = Task {
                await previousCleanup?.value
                await engineToCancel.cancel()
            }
        }
        recorder.stop()
        ready = false
        isPaused = false
        pausedEngineKind = nil
        pausedDuration = nil
        finishStart = nil
        pendingSamples.removeAll(keepingCapacity: false)
        state = .idle
        overlay.hide()
    }

    /// Huỷ task dán của tick và tăng token: tick cũ không dán muộn hay giành focus nữa.
    private func invalidateTickTask() {
        tickToken &+= 1
        tickTask?.cancel()
        tickTask = nil
    }

    /// Tick còn hiệu lực khi token chưa bị vô hiệu hoá và task chưa bị huỷ.
    private func isCurrentTick(_ token: Int) -> Bool {
        token == tickToken && !Task.isCancelled
    }

    /// Tick bị vô hiệu hoá trước khi dán được: mốc tick chưa từng dán thật nên phải bỏ;
    /// snapshot chỉ trả lại khi session gốc vẫn là session đang nghe (không đè lượt mới),
    /// và chỉ khi không có tick mới hơn đang giữ quyền xử lý mốc.
    private func abortStaleTick(token: Int, fromSession tickSession: DictationSession?, snapshot: String) {
        guard tickTask == nil else { return }
        overlay.invalidateTickBaseline()
        if let tickSession, session === tickSession, state == .recording {
            overlay.restoreTextIfEmpty(snapshot)
        }
    }
}

/// Chốt lượt thu và chèn kết quả; tách khỏi thân class cho gọn.
private extension DictationController {
    /// Lỗi hết hạn của lượt chốt ở `finishWithDeadline`.
    enum FinishTimeoutError: Error {
        case timedOut
    }

    /// Chạy `session.finish()` đua với trần `finishDeadline`: bên về trước thắng,
    /// bên thua bị huỷ để lượt chốt luôn kết thúc xác định sau tối đa ~45s.
    func finishWithDeadline(session: DictationSession) async throws -> DictationResult {
        try await withThrowingTaskGroup(of: DictationResult.self) { group in
            group.addTask { try await session.finish() }
            group.addTask {
                try await Task.sleep(for: Self.finishDeadline)
                throw FinishTimeoutError.timedOut
            }
            guard let first = try await group.next() else { throw DictationError.cancelled }
            group.cancelAll()
            return first
        }
    }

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
            let result = try await finishWithDeadline(session: session)
            await deliver(result, token: token, session: session)
        } catch DictationError.cancelled {
            DebugLog.write("finish cancelled")
        } catch FinishTimeoutError.timedOut {
            // Chốt quá trần tổng: huỷ session để engine không treo lượt sau, báo lỗi xác định.
            DebugLog.write("[dictation] finish timed out after 45s, cancelling session")
            await session.cancel()
            guard isProcessing(token, session: session) else { return }
            overlay.showError(DictationError.http(status: 0, message: "").localizedDescription)
        } catch DictationError.emptyAudio {
            guard isProcessing(token, session: session) else { return }
            DebugLog.write("finish empty audio")
            overlay.showError(L10n.string("dictation.error.emptyAudio"))
        } catch {
            guard isProcessing(token, session: session) else { return }
            DebugLog.write("finish failed \(error.localizedDescription)")
            overlay.showError(error.localizedDescription)
        }
        finishIdle(token, session: session)
    }

    /// Ráp chữ cuối từ final của engine: đã sửa tay thì buffer đó thắng toàn bộ;
    /// ngược lại cắt mốc commit khỏi cumulative rồi nối sau prefix đã chốt
    /// (cùng luồng nối liền, segment mới sau pause nối bằng một dấu cách).
    func assembledFinalText(_ finalText: String) -> String {
        if overlay.isEdited { return overlay.editedText }
        // Chỉ cắt mốc khỏi cumulative khi mốc tick còn hiệu lực (tick đã dán thành công);
        // mốc từ commit/pause không thuộc đường này thì baseline coi như rỗng.
        let baseline = overlay.tickBaselineActive ? overlay.commitBaseline : ""
        let strippedBaseline = OverlayModel.strippingBaseline(baseline, from: finalText)
        let segment = strippedBaseline.segment
        let sameStream = strippedBaseline.stripped
        return OverlayModel.joined(committedText: overlay.committedText, segment: segment, sameStream: sameStream)
    }

    /// Làm sạch rồi chèn transcript; rỗng thì báo lỗi thay vì copy chuỗi trống.
    /// User đã sửa tay trong HUD thì chèn buffer đã sửa thay vì text thô của engine.
    func deliver(_ result: DictationResult, token: Int, session: DictationSession) async {
        DebugLog.write("finish engine=\(result.engine.rawValue) textLen=\(result.text.count)")
        // Audio vượt trần 5 phút: phần cuối đã bị bỏ phải được surface thay vì mất im lặng.
        if result.isTruncated {
            DebugLog.write("[dictation] result truncated (5min cap)")
        }
        let useEdited = overlay.isEdited
        let sourceText = assembledFinalText(result.text)
        if useEdited {
            DebugLog.write("[dictation] edited buffer used len=\(sourceText.count)")
        }
        let cleaned = TranscriptPolisher.clean(
            sourceText,
            vocabulary: preferences.vocabulary,
            replacements: preferences.replacements
        )
        guard isProcessing(token, session: session) else { return }
        guard !cleaned.isEmpty else {
            if useEdited {
                DebugLog.write("[dictation] edited buffer empty after clean, skipping insertion")
            }
            DebugLog.write("finish empty transcript")
            overlay.showError(L10n.string("dictation.controller.emptyResult"))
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
        case .unconfirmed:
            // Chính sách thống nhất với tick: transcript ở lại trên clipboard để dán tay,
            // không khôi phục clipboard/mốc nào ở đường cuối này.
            DebugLog.write("[dictation] insert unconfirmed: transcript kept on clipboard")
            overlay.showResult(
                cleaned,
                engine: result.engine.displayName,
                pasted: false,
                latencyMilliseconds: latency,
                needsAccessibility: false
            )
        case let .blocked(reason):
            overlay.showError(reason)
        }
        if result.isTruncated {
            switch outcome {
            case .blocked:
                break
            default:
                overlay.showTruncatedNotice()
            }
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
        guard state == .recording, !isPaused else { return }
        // Mức micro thật cho waveform: RMS của chính buffer sắp đưa vào engine.
        overlay.setMicLevel(AudioPCM.rms(samples))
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
        isPaused = false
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
        isPaused = false
        finishStart = nil
        pendingSamples.removeAll(keepingCapacity: false)
        state = .idle
    }
}
