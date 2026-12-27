import AppKit
import Foundation

extension DictationController {
    /// Nút tick trên HUD: dán chữ đang hiển thị (kể cả đã sửa tay) vào app đích ngay,
    /// xoá HUD để nghe tiếp câu mới (đang paused thì resume nghe lại).
    func commitCurrentText() {
        guard state == .recording else { return }
        let wasPaused = isPaused
        let snapshot = overlay.currentText
        let cleaned = TranscriptPolisher.clean(
            snapshot,
            vocabulary: DictationAppContext.vocabulary(base: preferences.vocabulary, bundleID: currentTargetBundleID),
            replacements: ReplacementRules.merged(
                base: preferences.replacements,
                appReplacements: preferences.appReplacements,
                bundleID: currentTargetBundleID
            ),
            appendTerminalPeriod: DictationAppContext.shouldAppendTerminalPeriod(bundleID: currentTargetBundleID)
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
        tickPasteInFlight = true
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            guard let self else { return }
            let ready = await waitForTargetWindow(token: token, tickSession: tickSession, snapshot: snapshot)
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
            if isCurrentTick(token) {
                tickPasteInFlight = false
            }
            // Giữ panel suspended thêm 700ms khi có lệnh ⌘V thật để app đích kịp tiêu thụ
            // trước khi makeKey() giành lại focus; bỏ qua chờ thừa khi không hề dán.
            if outcome == .pasted || outcome == .unconfirmed {
                try? await Task.sleep(for: .milliseconds(700))
            }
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
            if current, state == .recording, session === tickSession, !supersededByNewerTick {
                if outcome == .unconfirmed {
                    DebugLog.write("[dictation] tick unconfirmed -> clipboard kept")
                } else if outcome != .pasted {
                    overlay.invalidateTickBaseline()
                    overlay.restoreTextIfEmpty(snapshot)
                }
            }
            if current {
                switch outcome {
                case .blocked:
                    break
                default:
                    preferences.recordRecentTranscript(cleaned)
                }
            }
            if current, wasPaused, state == .recording, isPaused {
                resumeRecording()
            }
        }
    }

    private func waitForTargetWindow(token: Int, tickSession: DictationSession?, snapshot: String) async -> Bool {
        var polls = 0
        var ready = false
        var focusedWindow = false
        let ownPid = ProcessInfo.processInfo.processIdentifier
        for _ in 0 ..< 100 {
            guard isCurrentTick(token) else {
                abortStaleTick(token: token, fromSession: tickSession, snapshot: snapshot)
                return false
            }
            polls += 1
            if let frontmost = NSWorkspace.shared.frontmostApplication,
               frontmost.processIdentifier != ownPid
            {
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
        let frontmostID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"
        DebugLog.write("[dictation] tick: frontmost=\(frontmostID) focusedWindow=\(focusedWindow) polls=\(polls)")
        return ready
    }
}
