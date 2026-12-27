import AppKit
import Foundation

/// Chốt lượt thu, chèn kết quả và xử lý audio; tách khỏi `DictationController.swift` cho gọn.
extension DictationController {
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

    /// Chạy đua startup với trần: bên nào xong trước thắng, startup treo không treo lượt chốt;
    /// huỷ task thua và đáp ứng huỷ của task gọi để không rò rỉ sleeper 11s.
    func awaitStartup(_ startup: Task<Void, Never>?) async {
        guard let startup else { return }
        let box = OnceResumeBox()
        let waitTask = Task {
            await startup.value
            box.resume()
        }
        let sleepTask = Task {
            try? await Task.sleep(for: Self.startupAwaitTimeout)
            box.resume()
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                box.store(continuation)
            }
        } onCancel: {
            sleepTask.cancel()
            waitTask.cancel()
            box.resume()
        }
        sleepTask.cancel()
        waitTask.cancel()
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
            if let startupError, startupError.sessionID == ObjectIdentifier(session) {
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
            vocabulary: DictationAppContext.vocabulary(base: preferences.vocabulary, bundleID: currentTargetBundleID),
            replacements: ReplacementRules.merged(
                base: preferences.replacements,
                appReplacements: preferences.appReplacements,
                bundleID: currentTargetBundleID
            ),
            appendTerminalPeriod: DictationAppContext.shouldAppendTerminalPeriod(bundleID: currentTargetBundleID)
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
        // Thả key focus khỏi HUD trước khi chèn (tương tự đường tick): nếu user vừa kéo
        // hoặc bấm control trên HUD, panel còn giữ key sẽ làm AX đọc trúng TextZ thay vì app đích.
        overlay.suspendForPaste()
        let outcome = await textInserter.insert(cleaned)
        guard isProcessing(token, session: session) else { return }
        lastResultEngine = result.engine.displayName
        handleDeliverOutcome(outcome, result: result, cleaned: cleaned)
    }

    /// Hiển thị kết quả chèn ở đường cuối: dán xong đóng HUD, các outcome còn lại giữ transcript
    /// trên clipboard/HUD, và mọi outcome không bị chặn đều vào ring-buffer khôi phục.
    private func handleDeliverOutcome(
        _ outcome: TextInserter.Outcome,
        result: DictationResult,
        cleaned: String
    ) {
        let latency = latencyMilliseconds
        DebugLog.write("insert outcome=\(outcome) latencyMs=\(latency ?? -1)")
        switch outcome {
        case .pasted:
            // Dán thành công thì đóng HUD luôn; chỉ giữ lại khi bị cắt do trần 5 phút để báo notice.
            if result.isTruncated {
                overlay.showResult(
                    cleaned,
                    engine: result.engine.displayName,
                    pasted: true,
                    latencyMilliseconds: latency,
                    needsAccessibility: false
                )
            } else {
                overlay.hide()
            }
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
        // Câu đã tới được đích (dán/copy/chưa xác nhận) thì vào ring-buffer để khôi phục khi cần.
        switch outcome {
        case .blocked:
            break
        default:
            preferences.recordRecentTranscript(cleaned)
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

    /// Chốt lượt khi đang paused: final segment rỗng nên kết quả là prefix đã commit
    /// (hoặc toàn bộ buffer đã sửa nếu user đã sửa tay), vẫn qua polish + inserter như thường.
    func endWhilePaused() {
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
        retryPasteToken &+= 1
        retryPasteTask?.cancel()
        retryPasteTask = nil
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
    func invalidateTickTask() {
        tickToken &+= 1
        tickTask?.cancel()
        tickTask = nil
        if tickPasteInFlight {
            tickPasteInFlight = false
            overlay.invalidateTickBaseline()
        }
    }

    /// Tick còn hiệu lực khi token chưa bị vô hiệu hoá và task chưa bị huỷ.
    func isCurrentTick(_ token: Int) -> Bool {
        token == tickToken && !Task.isCancelled
    }

    /// Tick bị vô hiệu hoá trước khi dán được: mốc tick chưa từng dán thật nên phải bỏ;
    /// snapshot chỉ trả lại khi session gốc vẫn là session đang nghe (không đè lượt mới),
    /// và chỉ khi không có tick mới hơn đang giữ quyền xử lý mốc.
    func abortStaleTick(token _: Int, fromSession tickSession: DictationSession?, snapshot: String) {
        guard tickTask == nil else { return }
        overlay.invalidateTickBaseline()
        if let tickSession, session === tickSession, state == .recording {
            overlay.restoreTextIfEmpty(snapshot)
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
    func pauseRecording() async {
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
        // Vô hiệu hoá session đồng bộ và nối cleanup vào sessionCleanupTask để pause nhanh
        // và resume luôn đợi transport cũ dọn xong trước khi mở session mới.
        if let engineToCancel = activeSession.invalidate() {
            let previousCleanup = sessionCleanupTask
            sessionCleanupTask = Task {
                await previousCleanup?.value
                await engineToCancel.cancel()
            }
        }
    }

    /// Resume: bỏ mốc commit trong model rồi mở session/micro mới; partial mới nối sau prefix.
    func resumeRecording() {
        guard state == .recording, isPaused else { return }
        DebugLog.write("resume")
        isPaused = false
        overlay.setPaused(false)
        overlay.beginNewSegment()
        startSession(candidates: currentCandidates, resetOverlay: false)
    }

    /// App đích có cửa sổ đang focused thật hay chưa: chỉ khi có thì ⌘V mới tới đúng chỗ.
    func hasFocusedWindow(pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(app, 0.25)
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value)
        return result == .success && value != nil
    }
}

/// Xử lý audio và vòng đời kết thúc; tách khỏi thân class cho gọn.
extension DictationController {
    func handle(_ samples: [Float]) {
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
    func enqueue(_ samples: [Float], into session: DictationSession) {
        let previous = appendTask
        appendTask = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled, self.session === session else { return }
            await session.append(samples)
        }
    }

    func drainAppends() async {
        let task = appendTask
        await task?.value
        if appendTask != nil {
            appendTask = nil
        }
    }

    /// Đệm audio trong lúc chờ engine, có trần để không phình bộ nhớ.
    func buffer(_ samples: [Float]) {
        let room = Self.maxPendingSamples - pendingSamples.count
        guard room > 0 else { return }
        if samples.count > room {
            pendingSamples.append(contentsOf: samples.prefix(room))
        } else {
            pendingSamples.append(contentsOf: samples)
        }
    }

    /// Xoá đệm trước khi await để không append trùng khi hai nhánh cùng gọi.
    func flushPending(into session: DictationSession) async {
        guard !pendingSamples.isEmpty else { return }
        let samples = pendingSamples
        pendingSamples.removeAll(keepingCapacity: true)
        await session.append(samples)
    }

    func isCurrent(_ token: Int, session: DictationSession) -> Bool {
        state == .recording && token == generation && self.session === session
    }

    func isProcessing(_ token: Int, session: DictationSession) -> Bool {
        state == .processing && token == generation && self.session === session
    }

    /// Trả về idle sau lỗi/không có nội dung, chỉ khi lượt này còn là lượt hiện tại.
    func finishIdle(_ token: Int, session: DictationSession) {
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

    func abortStartup(_ token: Int, session: DictationSession) {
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
