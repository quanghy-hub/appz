import AppKit
import ApplicationServices
import AppzPasteboard
import Carbon.HIToolbox
import Foundation

/// Chèn text vào app đang focus: clipboard + ⌘V rồi khôi phục clipboard.
/// Chờ modifier nhả hết trước khi ⌘V để Fn/⌥ còn giữ không biến thành phím tắt khác.
enum TextInserter {
    enum Outcome: Equatable {
        case pasted
        case copiedOnly
        /// Chỉ copy được vì thiếu quyền Accessibility (khác với các lý do an toàn khác).
        case copiedOnlyNeedsAccessibility
        /// Không đụng vào clipboard vì không thể khôi phục trung thực (promised/lazy item).
        case blocked(String)
        /// Đã gửi ⌘V nhưng đọc lại AX cho thấy field không nhận text: giữ transcript trên clipboard.
        case unconfirmed
    }

    enum PasteDelivery {
        case menu
        case pidPost
        case hid
    }

    /// Kết quả phân loại một snapshot đọc lại so với baseline/expectation.
    /// Chỉ các case success đầu mới được tính là đã dán.
    enum VerifyKind {
        case confirmed
        case contains
        case containsAnywhere
        case containsNormalized
        case stillInitial
        case mismatch
    }

    /// Dấu riêng ghi kèm transcript để biết clipboard vẫn là bản của mình:
    /// clipboard manager hay user copy thứ khác đều làm mất dấu này.
    static let transcriptMarker = AppzPasteboardMarker(
        type: NSPasteboard.PasteboardType("com.best.textz.transcript"),
        value: "1",
        extraTypes: [NSPasteboard.PasteboardType("org.nspasteboard.TransientType")]
    )
    static let restoreDelay = Duration.milliseconds(600)
    /// Khi user phải tự dán, transcript chỉ được nằm trên clipboard tối đa 60 s.
    static let cleanupDelay = Duration.seconds(60)

    /// Khoá dedup staging theo (pid, thời điểm process khởi động): pid có thể
    /// được tái dùng bởi một app khác sau khi app cũ chết.
    struct StagingKey: Hashable {
        let pid: pid_t
        let startTime: Date
    }

    /// Các (pid, startTime) đã staging `AXEnhancedUserInterface` thành công
    /// (cho target Chromium/Electron từ chối `AXManualAccessibility`).
    /// Chỉ chạm từ đường `@MainActor insert`.
    @MainActor static var enhancedUIKeys: Set<StagingKey> = []
    /// Các (pid, startTime) đã bật `AXManualAccessibility` thành công để đánh
    /// thức cây AX của Chromium/Electron (Helium). Chỉ chạm từ đường `@MainActor insert`.
    @MainActor static var manualA11yKeys: Set<StagingKey> = []

    static func stagingKey(for pid: pid_t) -> StagingKey {
        let startTime = NSWorkspace.shared.runningApplications
            .first { $0.processIdentifier == pid }?.launchDate ?? .distantPast
        return StagingKey(pid: pid, startTime: startTime)
    }

    /// Ngủ có nhận biết huỷ: `false` khi bị huỷ (kể cả khi `Task.sleep` throw
    /// vì huỷ) thay vì nuốt lỗi bằng `try?` như trước.
    static func sleepUnlessCancelled(_ duration: Duration) async -> Bool {
        do {
            try await Task.sleep(for: duration)
        } catch {
            return false
        }
        return !Task.isCancelled
    }

    @MainActor
    static func insert(_ text: String) async -> Outcome {
        let pasteboard = NSPasteboard.general
        let targetApp = NSWorkspace.shared.frontmostApplication
        let targetPID = targetApp?.processIdentifier
        let targetLabel = targetApp?.bundleIdentifier ?? "?"
        DebugLog.write("insert target=\(targetLabel) pid=\(targetPID ?? -1)")

        if let reason = copyOnlyReason(targetPID: targetPID) {
            return copyOnlyBeforePaste(text, reason: reason, pasteboard: pasteboard)
        }
        guard let snapshot = AppzPasteboard.snapshotWithChangeCount(of: pasteboard) else {
            DebugLog.write("insert: clipboard has promised/lazy items, blocked")
            return .blocked("Clipboard đang giữ file tạm, chưa thể dán an toàn. Hãy copy nội dung khác rồi thử lại.")
        }
        let savedItems = snapshot.items
        let snapshotChangeCount = snapshot.changeCount

        let firstSnapshot = await resolveInitialSnapshot(targetApp: targetApp, targetPID: targetPID)
        guard !Task.isCancelled else {
            DebugLog.write("insert: cancelled before writing clipboard")
            return .unconfirmed
        }
        let (adjustedText, prevLabel) = await adjustForContext(text, snapshot: firstSnapshot)
        DebugLog.write("[insert] contextJoin prev=\(prevLabel) adjusted=\(adjustedText != text)")

        let marker: Int
        switch AppzPasteboard.writeTextIfUnchanged(
            adjustedText,
            marker: transcriptMarker,
            expectedChangeCount: snapshotChangeCount,
            saving: savedItems,
            to: pasteboard
        ) {
        case let .written(changeCount):
            marker = changeCount
        case .changedExternally:
            DebugLog.write("insert: clipboard changed since snapshot, abort without writing")
            return .unconfirmed
        case .failed:
            DebugLog.write("insert: transcript write failed, clipboard untouched")
            return .blocked("Không ghi được clipboard nên chưa dán được. Hãy thử lại.")
        }

        if let heldOutcome = await ensureModifiersReleased(on: pasteboard, marker: marker) {
            return heldOutcome
        }
        if let reason = pasteBlockReason(targetPID: targetPID) {
            return keepOnClipboard("aborted before paste: \(reason)", on: pasteboard, changeCount: marker)
        }

        var currentSnapshot = firstSnapshot
        if let targetPID, let fresh = await readFocusedSnapshotAsync(targetPID: targetPID) {
            let changed = currentSnapshot == nil
                || fresh.value != currentSnapshot?.value
                || fresh.range.location != currentSnapshot?.range.location
                || fresh.range.length != currentSnapshot?.range.length
            if changed { currentSnapshot = fresh }
        }

        if let currentSnapshot, let targetPID {
            let expected = expectedAfterInsert(
                snapshotValue: currentSnapshot.value,
                snapshotRange: currentSnapshot.range,
                inserting: adjustedText
            )
            return await runPreparedDeliveryLadder(LadderConfig(
                targetPID: targetPID,
                targetLabel: targetLabel,
                adjustedText: adjustedText,
                initialSnapshot: currentSnapshot,
                initialExpected: expected,
                savedItems: savedItems,
                initialMarker: marker,
                pasteboard: pasteboard
            ))
        }

        return await performUnverifiableInsert(UnverifiablePasteConfig(
            targetPID: targetPID,
            targetLabel: targetLabel,
            adjustedText: adjustedText,
            savedItems: savedItems,
            marker: marker,
            pasteboard: pasteboard
        ))
    }
}

extension TextInserter {
    struct LadderSummary {
        let deliveredCount: Int
        let verifyStatus: String
        let abortedReason: String?
        let clipboardChangedExternally: Bool
        let currentMarker: Int
    }

    @MainActor
    static func finalizeUnconfirmedLadder(config: LadderConfig, summary: LadderSummary) -> Outcome {
        let finalStatus = summary.deliveredCount == 0 ? "neverDelivered" : summary.verifyStatus
        DebugLog.write("[insert] verify=\(finalStatus) attempts=\(summary.deliveredCount) target=\(config.targetLabel)")
        if summary.clipboardChangedExternally {
            DebugLog.write("insert: clipboard changed externally, left untouched")
            return .unconfirmed
        }
        _ = keepOnClipboard(
            summary.abortedReason.map { "aborted during ladder: \($0)" } ?? "unconfirmed paste",
            on: config.pasteboard,
            changeCount: summary.currentMarker
        )
        return .unconfirmed
    }

    @MainActor
    private static func performUnverifiableInsert(_ config: UnverifiablePasteConfig) async -> Outcome {
        if let reason = pasteBlockReason(targetPID: config.targetPID) {
            return keepOnClipboard("aborted before unverifiable paste: \(reason)", on: config.pasteboard, changeCount: config.marker)
        }
        guard !Task.isCancelled else {
            return keepOnClipboard("cancelled before unverifiable paste", on: config.pasteboard, changeCount: config.marker)
        }
        postUnverifiableCommandV(targetPID: config.targetPID)
        return await runUnverifiablePaste(config)
    }

    @MainActor
    private static func postUnverifiableCommandV(targetPID: pid_t?) {
        let posted: Bool = if let targetPID {
            postCommandVToPid(targetPID) || AppzPasteboard.postCommandV()
        } else {
            AppzPasteboard.postCommandV()
        }
        if !posted {
            DebugLog.write("[insert] unverifiable paste failed to create events")
        }
    }

    @MainActor
    private static func yieldFocusToTargetIfSelfFocused(_ targetApp: NSRunningApplication?) async {
        guard let targetApp else { return }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let targetPID = targetApp.processIdentifier
        guard targetPID != ownPID else { return }
        let selfFocused = await Task.detached(priority: .userInitiated) {
            let systemWide = AXUIElementCreateSystemWide()
            guard let focused = focusedElement(from: systemWide) else { return false }
            var focusedPID: pid_t = 0
            return AXUIElementGetPid(focused, &focusedPID) == .success && focusedPID == ownPID
        }.value
        guard selfFocused else { return }
        var released: [String] = []
        for window in NSApp.windows where window is NSPanel && (window.isKeyWindow || window.isVisible) {
            let responder = window.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
            released.append("\(type(of: window))(key:\(window.isKeyWindow),vis:\(window.isVisible),resp:\(responder))")
            window.makeFirstResponder(nil)
            if window.isKeyWindow {
                window.orderOut(nil)
            }
        }
        targetApp.activate()
        await Task.detached(priority: .userInitiated) {
            let appEl = AXUIElementCreateApplication(targetPID)
            _ = AXUIElementSetMessagingTimeout(appEl, 0.25)
            _ = AXUIElementSetAttributeValue(appEl, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            var winRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
               let win = AccessibilityAttributeCasting.element(from: winRef)
            {
                _ = AXUIElementSetMessagingTimeout(win, 0.25)
                _ = AXUIElementPerformAction(win, kAXRaiseAction as CFString)
            }
        }.value
        let panels = released.isEmpty ? "none" : released.joined(separator: ",")
        DebugLog.write("[insert] yielded focus from self to target pid=\(targetPID) panels=[\(panels)]")
        _ = await sleepUnlessCancelled(.milliseconds(80))
    }

    @MainActor
    private static func resolveInitialSnapshot(targetApp: NSRunningApplication?, targetPID: pid_t?) async -> FocusSnapshot? {
        guard let targetPID else { return nil }
        await yieldFocusToTargetIfSelfFocused(targetApp)
        if let first = await readFocusedSnapshotAsync(targetPID: targetPID) {
            return first
        }
        guard targetPID != ProcessInfo.processInfo.processIdentifier else { return nil }
        var wakeHitTestDone = false
        wakeTargetAX(pid: targetPID, hitTestDone: &wakeHitTestDone)
        let enhancedUIJustStaged = await stageEnhancedUI(pid: targetPID)
        // Chỉ chờ dài (3s) khi vừa bật thành công AXEnhancedUserInterface; nếu app từ chối
        // staging thì giữ ngân sách ngắn (~800ms) để không treo 3–4s làm user lệch focus.
        let wakeBudget: TimeInterval = enhancedUIJustStaged ? 3.0 : 0.8
        let wakeDeadline = Date().addingTimeInterval(wakeBudget)
        var polls = 0
        var unreadableFocusedReads = 0
        while Date() < wakeDeadline {
            polls += 1
            if let wakeSnapshot = await readFocusedSnapshotAsync(targetPID: targetPID) {
                DebugLog.write("[insert] snapshotReady polls=\(polls) ready=true")
                return wakeSnapshot
            }
            if await hasFocusedElementAsync(targetPID: targetPID) {
                unreadableFocusedReads += 1
                if unreadableFocusedReads >= 6 { break }
            } else {
                unreadableFocusedReads = 0
            }
            guard Date() < wakeDeadline else { break }
            if await !sleepUnlessCancelled(.milliseconds(50)) { break }
        }
        let diag = await diagnoseFocusedElementAsync(targetPID: targetPID)
        DebugLog.write("[insert] snapshotReady polls=\(polls) ready=false \(diag)")
        return nil
    }

    private static func adjustForContext(_ text: String, snapshot: FocusSnapshot?) async -> (String, String) {
        guard let snapshot else { return (text, "none") }
        if snapshot.valueIsStale {
            if snapshot.range.location == 0 {
                return (contextJoinAdjusted(text, value: "" as NSString, range: CFRange(location: 0, length: 0)), "START")
            }
            if snapshot.range.location > 0 {
                let loc = snapshot.range.location - 1
                let element = SendableAXElement(element: snapshot.element)
                let prevSlice = await Task.detached(priority: .userInitiated) {
                    stringForRange(CFRange(location: loc, length: 1), in: element.element)
                }.value
                if let prev = prevSlice?.last {
                    let adjusted = contextJoinAdjusted(text, value: String(prev) as NSString, range: CFRange(location: 1, length: 0))
                    return (adjusted, escapedPrevLabel(prev))
                }
            }
            return (text, "stale")
        }
        let adjusted = contextJoinAdjusted(text, value: snapshot.value, range: snapshot.range)
        let prevLabel: String = if snapshot.range.location == 0 {
            "START"
        } else if let prev = previousCharacter(in: snapshot.value, range: snapshot.range) {
            escapedPrevLabel(prev)
        } else {
            "none"
        }
        return (adjusted, prevLabel)
    }

    private static func ensureModifiersReleased(on pasteboard: NSPasteboard, marker: Int) async -> Outcome? {
        if await AppzPasteboard.waitForModifiersReleased(pollCount: 10, interval: .milliseconds(10)) {
            return nil
        }
        let flags = CGEventSource.flagsState(.combinedSessionState).rawValue
        DebugLog.write("insert: modifiers still held flags=0x\(String(flags, radix: 16)), clearing")
        AppzPasteboard.releaseStuckModifiers()
        let released = await AppzPasteboard.waitForModifiersReleased(pollCount: 10, interval: .milliseconds(10))
        let after = CGEventSource.flagsState(.combinedSessionState).rawValue
        DebugLog.write("insert: flags after clearing=0x\(String(after, radix: 16)) released=\(released)")
        return released ? nil : keepOnClipboard("modifiers still held after clearing", on: pasteboard, changeCount: marker)
    }
}
