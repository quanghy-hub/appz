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

    private enum PasteDelivery {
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
    private static let transcriptMarker = AppzPasteboardMarker(
        type: NSPasteboard.PasteboardType("com.best.textz.transcript"),
        value: "1",
        extraTypes: [NSPasteboard.PasteboardType("org.nspasteboard.TransientType")]
    )
    private static let restoreDelay = Duration.milliseconds(600)
    /// Khi user phải tự dán, transcript chỉ được nằm trên clipboard tối đa 60 s.
    private static let cleanupDelay = Duration.seconds(60)
    /// Khoá dedup staging theo (pid, thời điểm process khởi động): pid có thể
    /// được tái dùng bởi một app khác sau khi app cũ chết.
    private struct StagingKey: Hashable {
        let pid: pid_t
        let startTime: Date
    }

    /// Các (pid, startTime) đã staging `AXEnhancedUserInterface` thành công
    /// (cho target Chromium/Electron từ chối `AXManualAccessibility`).
    /// Chỉ chạm từ đường `@MainActor insert`.
    @MainActor private static var enhancedUIKeys: Set<StagingKey> = []
    /// Các (pid, startTime) đã bật `AXManualAccessibility` thành công để đánh
    /// thức cây AX của Chromium/Electron (Helium). Chỉ chạm từ đường `@MainActor insert`.
    @MainActor private static var manualA11yKeys: Set<StagingKey> = []

    private static func stagingKey(for pid: pid_t) -> StagingKey {
        let startTime = NSWorkspace.shared.runningApplications
            .first { $0.processIdentifier == pid }?.launchDate ?? .distantPast
        return StagingKey(pid: pid, startTime: startTime)
    }

    /// Ngủ có nhận biết huỷ: `false` khi bị huỷ (kể cả khi `Task.sleep` throw
    /// vì huỷ) thay vì nuốt lỗi bằng `try?` như trước.
    private static func sleepUnlessCancelled(_ duration: Duration) async -> Bool {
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
        // App đích tại thời điểm có yêu cầu chèn. ⌘V chỉ được gửi nếu app trước vẫn là app này.
        let targetApp = NSWorkspace.shared.frontmostApplication
        let targetPID = targetApp?.processIdentifier
        DebugLog.write("insert target=\(targetApp?.bundleIdentifier ?? "?") pid=\(targetPID ?? -1)")

        // Không gửi được ⌘V: transcript vẫn phải lên clipboard để user tự dán.
        if let reason = copyOnlyReason(targetPID: targetPID) {
            return copyOnlyBeforePaste(text, reason: reason, pasteboard: pasteboard)
        }

        // Chụp `changeCount` cùng lúc với snapshot: mọi thay đổi clipboard sau
        // thời điểm này (vd user copy trong lúc chờ AX wake ~3s) đều bị phát hiện
        // trước mỗi lần ghi và huỷ dán thay vì ghi đè lên bản mới của user.
        guard let snapshot = AppzPasteboard.snapshotWithChangeCount(of: pasteboard) else {
            // Không thể khôi phục trung thực (promised/lazy): tuyệt đối không ghi đè.
            DebugLog.write("insert: clipboard has promised/lazy items, blocked")
            return .blocked("Clipboard đang giữ file tạm, chưa thể dán an toàn. Hãy copy nội dung khác rồi thử lại.")
        }
        let savedItems = snapshot.items
        let snapshotChangeCount = snapshot.changeCount

        // Đọc snapshot field trước khi ghi clipboard để chỉnh khoảng trắng đầu text
        // theo ký tự ngay trước caret; không đọc được thì giữ nguyên text.
        var firstSnapshot = targetPID.flatMap { readFocusedSnapshot(targetPID: $0) }
        // Target Chromium/Electron (vd Helium) từ chối `AXManualAccessibility`
        // với -25205 nên snapshot đầu có thể nil khi cây AX còn lạnh sau idle/
        // đổi app. Stage `AXEnhancedUserInterface` một lần cho pid rồi poll
        // snapshot tới 60 lần cách nhau 50ms (~3s): chính các lần đọc lặp lại
        // đánh thức cây trong vài trăm ms. Warm/native thì đọc đầu đã trúng,
        // không tốn thêm thời gian. Vẫn nil hết polling thì giữ đường heuristic
        // unverifiable cũ (không chặn dán các field có AXValue nil vĩnh viễn).
        if firstSnapshot == nil, let targetPID,
           targetPID != ProcessInfo.processInfo.processIdentifier {
            var wakeHitTestDone = false
            wakeTargetAX(pid: targetPID, hitTestDone: &wakeHitTestDone)
            await stageEnhancedUI(pid: targetPID)
            // Deadline tường ~3s cho việc wake polling (không chỉ đếm số lần poll):
            // mỗi lần đọc AX có thể tốn tới vài trăm ms timeout nên đếm poll thuần
            // có thể đóng băng MainActor vượt xa 3s. Đồng thời bail sớm khi đã có
            // focused element nhưng element đó không có value/range sau vài lần đọc
            // liên tiếp (field không đọc được vĩnh viễn thì poll tiếp cũng vô ích).
            let wakeDeadline = Date().addingTimeInterval(3)
            var polls = 0
            var unreadableFocusedReads = 0
            while Date() < wakeDeadline {
                polls += 1
                if let wakeSnapshot = readFocusedSnapshot(targetPID: targetPID) {
                    firstSnapshot = wakeSnapshot
                    break
                }
                if hasFocusedElement(targetPID: targetPID) {
                    unreadableFocusedReads += 1
                    if unreadableFocusedReads >= 6 {
                        break
                    }
                } else {
                    unreadableFocusedReads = 0
                }
                guard Date() < wakeDeadline else { break }
                if await !sleepUnlessCancelled(.milliseconds(50)) { break }
            }
            DebugLog.write("[insert] snapshotReady polls=\(polls) ready=\(firstSnapshot != nil)")
        }
        let adjustedText: String
        let prevLabel: String
        if let firstSnapshot {
            adjustedText = contextJoinAdjusted(text, value: firstSnapshot.value, range: firstSnapshot.range)
            if firstSnapshot.range.location == 0 {
                prevLabel = "START"
            } else if let prev = previousCharacter(in: firstSnapshot.value, range: firstSnapshot.range) {
                prevLabel = escapedPrevLabel(prev)
            } else {
                prevLabel = "none"
            }
        } else {
            adjustedText = text
            prevLabel = "none"
        }
        DebugLog.write("[insert] contextJoin prev=\(prevLabel) adjusted=\(adjustedText != text)")

        let marker: Int
        switch AppzPasteboard.writeTextIfUnchanged(
            adjustedText,
            marker: transcriptMarker,
            expectedChangeCount: snapshotChangeCount,
            saving: savedItems,
            to: pasteboard
        ) {
        case .written(let changeCount):
            marker = changeCount
        case .changedExternally:
            // Clipboard đổi trong lúc chờ (wake/đọc AX): không đụng vào bản mới.
            DebugLog.write("insert: clipboard changed since snapshot, abort without writing")
            return .unconfirmed
        case .failed:
            DebugLog.write("insert: transcript write failed, clipboard untouched")
            return .blocked("Không ghi được clipboard nên chưa dán được. Hãy thử lại.")
        }

        // Ân hạn ngắn (~50ms) cho phím còn giữ thật; quá hạn đó thì coi là cờ kẹt của
        // phím tắt tổng hợp và xoá ngay thay vì chờ hết 400ms mặc định dùng chung.
        if await !AppzPasteboard.waitForModifiersReleased(pollCount: 5, interval: .milliseconds(10)) {
            // Phím tắt tổng hợp (TapMouse) đôi khi để lại cờ modifier trong session state dù
            // không còn ai giữ. Nếu không xoá, app đích nhận ⌥⌘V thay vì ⌘V và không dán.
            let flags = CGEventSource.flagsState(.combinedSessionState).rawValue
            DebugLog.write("insert: modifiers still held flags=0x\(String(flags, radix: 16)), clearing")
            AppzPasteboard.releaseStuckModifiers()
            // Chờ cờ nhả thật sau khi xoá (thường đọc được ngay) thay vì ngủ cố định 40ms;
            // cờ vẫn kẹt sau lần thử xoá thì không dán bừa (⌥⌘V/⇧⌘V là phím tắt khác
            // của app đích): huỷ về copiedOnly, transcript nằm lại trên clipboard.
            let releasedAfterClearing = await AppzPasteboard.waitForModifiersReleased(pollCount: 5, interval: .milliseconds(10))
            let after = CGEventSource.flagsState(.combinedSessionState).rawValue
            DebugLog.write("insert: flags after clearing=0x\(String(after, radix: 16)) released=\(releasedAfterClearing)")
            guard releasedAfterClearing else {
                return keepOnClipboard("modifiers still held after clearing", on: pasteboard, changeCount: marker)
            }
        }

        if let reason = pasteBlockReason(targetPID: targetPID) {
            return keepOnClipboard("aborted before paste: \(reason)", on: pasteboard, changeCount: marker)
        }

        // Chuẩn bị kỳ vọng đọc lại từ snapshot đầu + adjustedText. Không đọc được thì unverifiable.
        var initialValue = firstSnapshot?.value
        var initialRange = firstSnapshot?.range
        var initialElement = firstSnapshot?.element
        var expectedValue: NSString?
        var expectedRange: CFRange?
        if let firstSnapshot {
            let expected = expectedAfterInsert(snapshotValue: firstSnapshot.value, snapshotRange: firstSnapshot.range, inserting: adjustedText)
            expectedValue = expected.value
            expectedRange = expected.range
        }

        // Ngay trước ⌘V đọc lại snapshot: field đổi trong lúc chờ thì dựng lại kỳ vọng
        // từ snapshot mới + adjustedText (không tính lại adjustment).
        if let targetPID, let freshSnapshot = readFocusedSnapshot(targetPID: targetPID) {
            let changed = initialValue == nil
                || freshSnapshot.value != initialValue
                || freshSnapshot.range.location != initialRange?.location
                || freshSnapshot.range.length != initialRange?.length
            if changed {
                initialValue = freshSnapshot.value
                initialRange = freshSnapshot.range
                initialElement = freshSnapshot.element
                let expected = expectedAfterInsert(snapshotValue: freshSnapshot.value, snapshotRange: freshSnapshot.range, inserting: adjustedText)
                expectedValue = expected.value
                expectedRange = expected.range
            }
        }

        // Đường prepared (đọc được kỳ vọng) không post ⌘V HID ở đây: ladder dưới thử
        // menu Paste trước rồi mới tới pidPost/HID, dừng ở delivery đầu tiên verified.
        // Đường unverifiable giữ nguyên first-post + rescue cũ.
        let hasPreparedExpectation = initialValue != nil && initialRange != nil
            && expectedValue != nil && expectedRange != nil && targetPID != nil
        if !hasPreparedExpectation {
            // Re-validate ngay trước delivery này như mọi delivery khác.
            if let reason = pasteBlockReason(targetPID: targetPID) {
                return keepOnClipboard("aborted before unverifiable paste: \(reason)", on: pasteboard, changeCount: marker)
            }
            if !AppzPasteboard.postCommandV() {
                DebugLog.write("[insert] unverifiable postCommandV failed to create events")
            }
        }
        // Khôi phục clipboard ở nền sau khi app đích kịp tiêu thụ lệnh dán. Task thừa hưởng
        // MainActor; clipboard manager ghi đè trong lúc chờ thì `owns` mất dấu và bỏ khôi phục
        // như trước. Giữ handle để huỷ khôi phục khi đọc lại AX chứng minh field không nhận text.
        let restoreTask = Task {
            guard await sleepUnlessCancelled(restoreDelay), !Task.isCancelled else { return }
            // owns + restore trong một bước nguyên tử ở AppzPasteboard.
            switch AppzPasteboard.restoreIfOwned(savedItems, to: pasteboard, changeCount: marker, marker: transcriptMarker) {
            case .restored:
                break
            case .notOwned:
                DebugLog.write("insert: clipboard replaced after paste, skip restore")
            case .failed:
                DebugLog.write("insert: clipboard restore failed after paste")
            }
        }

        // Đọc lại field sau khi dán (14 x 50ms): khớp kỳ vọng hoặc chứa text tại vị trí cũ
        // thì coi như đã dán; vẫn giữ nguyên hay lệch khác đều poll tiếp vì app có thể
        // chuẩn hoá text bất đồng bộ. Không chuẩn bị được kỳ vọng thì unverifiable.
        if let initialValue, let initialRange, let expectedValue, let expectedRange, let targetPID {
            restoreTask.cancel()
            let label = targetApp?.bundleIdentifier ?? "?"
            var currentMarker = marker
            var deliveredCount = 0
            var abortedReason: String?
            var clipboardChangedExternally = false
            var verifyStatus = "stillInitial"
            let deliveries: [PasteDelivery] = [.menu, .pidPost, .hid]
            deliveryLoop: for (index, delivery) in deliveries.enumerated() {
                let confirmedToken: String
                let containsToken: String
                let containsAnywhereToken: String
                let containsNormalizedToken: String
                switch delivery {
                case .menu:
                    confirmedToken = "menuConfirmed"
                    containsToken = "menuContains"
                    containsAnywhereToken = "menuContainsAnywhere"
                    containsNormalizedToken = "menuContainsNormalized"
                case .pidPost:
                    confirmedToken = "pidPostConfirmed"
                    containsToken = "pidPostContains"
                    containsAnywhereToken = "pidPostContainsAnywhere"
                    containsNormalizedToken = "pidPostContainsNormalized"
                case .hid:
                    confirmedToken = "hidConfirmed"
                    containsToken = "hidContains"
                    containsAnywhereToken = "hidContainsAnywhere"
                    containsNormalizedToken = "hidContainsNormalized"
                }
                func token(for kind: VerifyKind) -> String {
                    switch kind {
                    case .confirmed: return confirmedToken
                    case .contains: return containsToken
                    case .containsAnywhere: return containsAnywhereToken
                    case .containsNormalized: return containsNormalizedToken
                    case .stillInitial: return "stillInitial"
                    case .mismatch: return "mismatch"
                    }
                }
                if index > 0 {
                    restoreTask.cancel()
                    // Chỉ ghi lại khi clipboard vẫn là bản transcript của lần gửi trước:
                    // user copy xen vào giữa ladder thì không ghi đè, huỷ ladder.
                    switch AppzPasteboard.writeTextIfUnchanged(
                        adjustedText,
                        marker: transcriptMarker,
                        expectedChangeCount: currentMarker,
                        saving: savedItems,
                        to: pasteboard
                    ) {
                    case .written(let newMarker):
                        currentMarker = newMarker
                    case .changedExternally:
                        DebugLog.write("[insert] clipboard changed during ladder, abort without writing")
                        clipboardChangedExternally = true
                        break deliveryLoop
                    case .failed:
                        break deliveryLoop
                    }
                }
                let attemptInitial = readFocusedSnapshot(targetPID: targetPID)
                var baselineValue: NSString
                var baselineRange: CFRange
                var baselineExpectedValue: NSString
                var baselineExpectedRange: CFRange
                var baselineElement: AXUIElement?
                if let attemptInitial {
                    baselineValue = attemptInitial.value
                    baselineRange = attemptInitial.range
                    baselineElement = attemptInitial.element
                    let expected = expectedAfterInsert(
                        snapshotValue: attemptInitial.value,
                        snapshotRange: attemptInitial.range,
                        inserting: adjustedText
                    )
                    baselineExpectedValue = expected.value
                    baselineExpectedRange = expected.range
                } else if delivery == .menu {
                    // Field không đọc được thì menu press không kiểm chứng được: bỏ qua không bấm.
                    continue
                } else {
                    baselineValue = initialValue
                    baselineRange = initialRange
                    baselineElement = initialElement
                    baselineExpectedValue = expectedValue
                    baselineExpectedRange = expectedRange
                }
                // Re-validate ngay trước delivery: frontmost vẫn là target, secure
                // input tắt, focused element vẫn là element đã chụp baseline.
                // Snapshot đọc lại ở đây cũng làm baseline tươi nhất có thể.
                if let reason = preDeliveryBlockReason(targetPID: targetPID, baselineElement: baselineElement) {
                    DebugLog.write("[insert] delivery aborted before \(delivery): \(reason)")
                    abortedReason = reason
                    break deliveryLoop
                }
                if let baselineElement,
                   let preDelivery = readFocusedSnapshot(targetPID: targetPID),
                   sameElement(preDelivery.element, baselineElement),
                   preDelivery.value != baselineValue
                       || preDelivery.range.location != baselineRange.location
                       || preDelivery.range.length != baselineRange.length {
                    baselineValue = preDelivery.value
                    baselineRange = preDelivery.range
                    let expected = expectedAfterInsert(snapshotValue: preDelivery.value, snapshotRange: preDelivery.range, inserting: adjustedText)
                    baselineExpectedValue = expected.value
                    baselineExpectedRange = expected.range
                }
                var delivered = false
                switch delivery {
                case .menu:
                    guard let item = findEditPasteMenuItem(pid: targetPID) else {
                        continue
                    }
                    // Đọc lại ngay trước khi bấm: vẫn đúng focused element đã chụp
                    // baseline và frontmost/secure-input vẫn sạch; baseline được làm
                    // tươi từ lần đọc sát nút này nếu field vừa thay đổi.
                    if let reason = preDeliveryBlockReason(targetPID: targetPID, baselineElement: baselineElement) {
                        DebugLog.write("[insert] menuPaste aborted before press: \(reason)")
                        abortedReason = reason
                        break deliveryLoop
                    }
                    if let baselineElement,
                       let prePress = readFocusedSnapshot(targetPID: targetPID),
                       sameElement(prePress.element, baselineElement) {
                        baselineValue = prePress.value
                        baselineRange = prePress.range
                        let expected = expectedAfterInsert(snapshotValue: prePress.value, snapshotRange: prePress.range, inserting: adjustedText)
                        baselineExpectedValue = expected.value
                        baselineExpectedRange = expected.range
                    }
                    let err = AXUIElementPerformAction(item, kAXPressAction as CFString)
                    DebugLog.write("[insert] menuPaste press err=\(err.rawValue)")
                    guard err == .success else {
                        continue
                    }
                    delivered = true
                case .pidPost:
                    let eventSource = CGEventSource(stateID: .combinedSessionState)
                    guard let keyDown = CGEvent(keyboardEventSource: eventSource, virtualKey: 9, keyDown: true),
                          let keyUp = CGEvent(keyboardEventSource: eventSource, virtualKey: 9, keyDown: false) else {
                        DebugLog.write("[insert] pidPostCmdV failed to create events")
                        continue
                    }
                    keyDown.flags = .maskCommand
                    keyUp.flags = .maskCommand
                    keyDown.postToPid(targetPID)
                    keyUp.postToPid(targetPID)
                    DebugLog.write("[insert] pidPostCmdV pid=\(targetPID)")
                    delivered = true
                case .hid:
                    delivered = AppzPasteboard.postCommandV()
                    if !delivered {
                        DebugLog.write("[insert] hid postCommandV failed to create events")
                    }
                }
                guard delivered else { continue }
                deliveredCount += 1
                var status: String?
                var lastKind: VerifyKind?
                for _ in 0..<14 {
                    if await !sleepUnlessCancelled(.milliseconds(50)) { break }
                    guard let snapshot = readFocusedSnapshot(targetPID: targetPID) else { continue }
                    // Chỉ tín nhiệm snapshot từ đúng element đã chụp baseline.
                    if let baselineElement, !sameElement(snapshot.element, baselineElement) { continue }
                    let kind = classifyVerify(
                        snapshotValue: snapshot.value,
                        snapshotRange: snapshot.range,
                        baselineValue: baselineValue,
                        baselineRange: baselineRange,
                        expectedValue: baselineExpectedValue,
                        expectedRange: baselineExpectedRange,
                        insertedText: adjustedText
                    )
                    lastKind = kind
                    switch kind {
                    case .confirmed, .contains, .containsAnywhere, .containsNormalized:
                        status = token(for: kind)
                    case .stillInitial, .mismatch:
                        break
                    }
                    if status != nil { break }
                }
                let classified: String
                if let status {
                    classified = status
                } else if let lastKind {
                    classified = token(for: lastKind)
                } else {
                    classified = "mismatch"
                }
                verifyStatus = classified
                if status != nil {
                    scheduleClipboardRestore(on: pasteboard, changeCount: currentMarker, saving: savedItems)
                    DebugLog.write("[insert] verify=\(classified) attempts=\(deliveredCount) target=\(label)")
                    return .pasted
                }
                if classified == "mismatch" {
                    break deliveryLoop
                }
                // stillInitial: delivery bị nuốt hoặc chưa kịp đáp xuống, field nguyên
                // vẹn nên thử delivery tiếp theo — nhưng trước khi gửi lại phải
                // quiesce: delivery vừa rồi có thể đáp xuống trễ, gửi thêm một lần
                // nữa sẽ dán trùng. Poll tới khi snapshot ổn định (3 lần đọc giống
                // hệt cách nhau 50ms, tối đa ~600ms); nếu trong lúc chờ field nhận
                // text thì thành công luôn, không post thêm lần nào nữa.
                if index < deliveries.count - 1 {
                    var stableReads = 0
                    var lastStableValue: NSString?
                    var lastStableRange: CFRange?
                    var quiesceReads = 0
                    while quiesceReads < 12, stableReads < 3 {
                        if await !sleepUnlessCancelled(.milliseconds(50)) { break }
                        quiesceReads += 1
                        guard let snapshot = readFocusedSnapshot(targetPID: targetPID),
                              baselineElement == nil || sameElement(snapshot.element, baselineElement) else {
                            stableReads = 0
                            lastStableValue = nil
                            lastStableRange = nil
                            continue
                        }
                        let kind = classifyVerify(
                            snapshotValue: snapshot.value,
                            snapshotRange: snapshot.range,
                            baselineValue: baselineValue,
                            baselineRange: baselineRange,
                            expectedValue: baselineExpectedValue,
                            expectedRange: baselineExpectedRange,
                            insertedText: adjustedText
                        )
                        switch kind {
                        case .confirmed, .contains, .containsAnywhere, .containsNormalized:
                            let token = token(for: kind)
                            scheduleClipboardRestore(on: pasteboard, changeCount: currentMarker, saving: savedItems)
                            DebugLog.write("[insert] verify=\(token) attempts=\(deliveredCount) target=\(label) quiesced=true")
                            return .pasted
                        case .mismatch:
                            DebugLog.write("[insert] quiesce conflicting change, abort ladder")
                            abortedReason = "focused field changed during quiesce"
                            break deliveryLoop
                        case .stillInitial:
                            break
                        }
                        if snapshot.value == lastStableValue,
                           snapshot.range.location == lastStableRange?.location,
                           snapshot.range.length == lastStableRange?.length {
                            stableReads += 1
                        } else {
                            stableReads = 1
                            lastStableValue = snapshot.value
                            lastStableRange = snapshot.range
                        }
                    }
                }
            }
            if deliveredCount == 0 {
                verifyStatus = "neverDelivered"
            }
            DebugLog.write("[insert] verify=\(verifyStatus) attempts=\(deliveredCount) target=\(label)")
            restoreTask.cancel()
            if clipboardChangedExternally {
                // Clipboard của user đã thay transcript: không đụng vào, không hẹn
                // cleanup cho nội dung không còn là của mình.
                DebugLog.write("insert: clipboard changed externally, left untouched")
                return .unconfirmed
            }
            _ = keepOnClipboard(abortedReason.map { "aborted during ladder: \($0)" } ?? "unconfirmed paste", on: pasteboard, changeCount: currentMarker)
            return .unconfirmed
        } else {
            restoreTask.cancel()
            let rescueTargetLabel = targetApp?.bundleIdentifier ?? "?"
            // Text rỗng/toàn khoảng trắng không bao giờ được tính là đã dán:
            // `contains("")` luôn đúng nên phải chặn từ đầu.
            let meaningfulText = !adjustedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            var containsAfterFirstPaste = false
            var readableAbsentOnFirstPaste = false
            if let targetPID {
                var sawReadableSnapshot = false
                for _ in 0..<16 {
                    if await !sleepUnlessCancelled(.milliseconds(50)) { break }
                    guard let snapshot = readFocusedSnapshot(targetPID: targetPID) else { continue }
                    sawReadableSnapshot = true
                    if meaningfulText, (snapshot.value as String).contains(adjustedText) {
                        containsAfterFirstPaste = true
                        break
                    }
                }
                readableAbsentOnFirstPaste = sawReadableSnapshot && !containsAfterFirstPaste
            }
            if containsAfterFirstPaste {
                scheduleClipboardRestore(on: pasteboard, changeCount: marker, saving: savedItems)
                DebugLog.write("[insert] verify=unverifiableContains target=\(rescueTargetLabel)")
                return .pasted
            }
            guard readableAbsentOnFirstPaste else {
                // Không đọc được field lần nào (never-readable): không có bằng chứng
                // đã dán nên coi là unconfirmed và giữ transcript trên clipboard,
                // không hẹn khôi phục clipboard đúng giờ.
                _ = keepOnClipboard("unverifiable paste (never readable)", on: pasteboard, changeCount: marker)
                DebugLog.write("[insert] verify=unverifiableFinal target=\(rescueTargetLabel)")
                return .unconfirmed
            }
            if let reason = pasteBlockReason(targetPID: targetPID) {
                _ = keepOnClipboard("aborted before repost: \(reason)", on: pasteboard, changeCount: marker)
                DebugLog.write("[insert] verify=stillMissing target=\(rescueTargetLabel) abort=\(reason)")
                return .unconfirmed
            }
            if !AppzPasteboard.postCommandV() {
                DebugLog.write("[insert] unverifiable repost postCommandV failed to create events")
            }
            var containsAfterRepost = false
            if let targetPID {
                for _ in 0..<16 {
                    if await !sleepUnlessCancelled(.milliseconds(50)) { break }
                    guard let snapshot = readFocusedSnapshot(targetPID: targetPID) else { continue }
                    if meaningfulText, (snapshot.value as String).contains(adjustedText) {
                        containsAfterRepost = true
                        break
                    }
                }
            }
            if containsAfterRepost {
                scheduleClipboardRestore(on: pasteboard, changeCount: marker, saving: savedItems)
                DebugLog.write("[insert] verify=repostContains target=\(rescueTargetLabel)")
                return .pasted
            }
            _ = keepOnClipboard("unconfirmed paste after retry", on: pasteboard, changeCount: marker)
            DebugLog.write("[insert] verify=stillMissing target=\(rescueTargetLabel)")
            return .unconfirmed
        }
    }

    // MARK: - Outcomes

    /// Đường chỉ copy: ghi transcript ngay (kèm snapshot cũ) rồi hẹn xoá sau `cleanupDelay`.
    @MainActor
    private static func copyOnlyBeforePaste(
        _ text: String,
        reason: String,
        pasteboard: NSPasteboard
    ) -> Outcome {
        guard let snapshot = AppzPasteboard.snapshotWithChangeCount(of: pasteboard) else {
            DebugLog.write("insert: clipboard has promised/lazy items, blocked")
            return .blocked(
                "Clipboard đang giữ file tạm, chưa thể dán an toàn. "
                    + "Hãy copy nội dung khác rồi thử lại."
            )
        }
        DebugLog.write("insert: copy only before paste (\(reason)) len=\(text.count)")
        return copyOnly(
            text,
            to: pasteboard,
            saving: snapshot.items,
            expectedChangeCount: snapshot.changeCount,
            needsAccessibility: reason == "no accessibility trust"
        )
    }

    private static func copyOnly(
        _ text: String,
        to pasteboard: NSPasteboard,
        saving savedItems: [NSPasteboardItem],
        expectedChangeCount: Int? = nil,
        needsAccessibility: Bool
    ) -> Outcome {
        let marker: Int
        switch AppzPasteboard.writeTextIfUnchanged(
            text,
            marker: transcriptMarker,
            expectedChangeCount: expectedChangeCount,
            saving: savedItems,
            to: pasteboard
        ) {
        case .written(let changeCount):
            marker = changeCount
        case .changedExternally:
            DebugLog.write("insert: clipboard changed since snapshot, copy aborted without writing")
            return .unconfirmed
        case .failed:
            DebugLog.write("insert: transcript write failed, clipboard untouched")
            return .blocked("Không ghi được clipboard nên chưa copy được. Hãy thử lại.")
        }
        return keepOnClipboard(
            "copy only",
            on: pasteboard,
            changeCount: marker,
            needsAccessibility: needsAccessibility
        )
    }

    private static func keepOnClipboard(
        _ reason: String,
        on pasteboard: NSPasteboard,
        changeCount: Int,
        needsAccessibility: Bool = false
    ) -> Outcome {
        DebugLog.write("insert: transcript left on clipboard (\(reason))")
        AppzPasteboard.scheduleCleanup(
            of: pasteboard,
            changeCount: changeCount,
            marker: transcriptMarker,
            after: cleanupDelay
        )
        return needsAccessibility ? .copiedOnlyNeedsAccessibility : .copiedOnly
    }

    /// Khôi phục clipboard ở nền sau khi app đích kịp tiêu thụ lệnh dán. Task thừa hưởng
    /// MainActor; clipboard manager ghi đè trong lúc chờ thì `owns` mất dấu và bỏ khôi phục
    /// như trước. Chỉ gọi sau outcome `.pasted` cuối cùng (xem đường cứu hộ unverifiable).
    @MainActor
    private static func scheduleClipboardRestore(
        on pasteboard: NSPasteboard,
        changeCount marker: Int,
        saving savedItems: [NSPasteboardItem]
    ) {
        Task {
            guard await sleepUnlessCancelled(restoreDelay), !Task.isCancelled else { return }
            // owns + restore nguyên tử trong AppzPasteboard; chỉ gọi từ các
            // nhánh đã xác nhận `.pasted`.
            switch AppzPasteboard.restoreIfOwned(savedItems, to: pasteboard, changeCount: marker, marker: transcriptMarker) {
            case .restored:
                break
            case .notOwned:
                DebugLog.write("insert: clipboard replaced after paste, skip restore")
            case .failed:
                DebugLog.write("insert: clipboard restore failed after paste")
            }
        }
    }

    // MARK: - Verify classification

    /// Phân loại snapshot đọc lại so với baseline chụp ngay trước delivery.
    /// Mọi success đều đòi hỏi text có nghĩa (sau trim không rỗng) và field
    /// thật sự thay đổi so với baseline — text đã có sẵn từ trước trong field
    /// không được tính là dán thành công. Value giữ nguyên nhưng caret/range
    /// trôi là `stillInitial` (thử lại được); value thay đổi theo hướng xung
    /// đột (không khớp kỳ vọng theo bất kỳ cách nào) mới là `mismatch`.
    private static func classifyVerify(
        snapshotValue: NSString,
        snapshotRange: CFRange,
        baselineValue: NSString,
        baselineRange: CFRange,
        expectedValue: NSString,
        expectedRange: CFRange,
        insertedText: String
    ) -> VerifyKind {
        let valueChanged = snapshotValue != baselineValue
        let rangeChanged = snapshotRange.location != baselineRange.location
            || snapshotRange.length != baselineRange.length
        let changed = valueChanged || rangeChanged
        let meaningful = !insertedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard meaningful else {
            return valueChanged ? .mismatch : .stillInitial
        }
        if changed,
           snapshotValue == expectedValue,
           snapshotRange.location == expectedRange.location,
           snapshotRange.length == expectedRange.length {
            return .confirmed
        }
        if changed,
           baselineRange.location >= 0, baselineRange.location <= snapshotValue.length,
           snapshotValue.substring(from: baselineRange.location).hasPrefix(insertedText) {
            return .contains
        }
        if changed,
           normalizedForVerify(snapshotValue as String) != normalizedForVerify(baselineValue as String),
           isNormalizedEqual(snapshotValue: snapshotValue, expectedValue: expectedValue, baselineValue: baselineValue, baselineRange: baselineRange, insertedText: insertedText) {
            return .containsNormalized
        }
        if valueChanged,
           (snapshotValue as String).contains(insertedText),
           !(baselineValue as String).contains(insertedText) {
            return .containsAnywhere
        }
        if !valueChanged {
            return .stillInitial
        }
        return .mismatch
    }

    /// Chuẩn hoá cho phép so khớp sau khi app đích biến đổi text bất đồng bộ:
    /// dấu câu thông minh (smart quotes/dashes/ellipsis) về dạng thẳng/thường.
    private static func normalizedForVerify(_ text: String) -> String {
        var result = text
        let replacements: [(String, String)] = [
            ("\u{2018}", "'"), ("\u{2019}", "'"),
            ("\u{201C}", "\""), ("\u{201D}", "\""),
            ("\u{201A}", ","), ("\u{201E}", "\""),
            ("\u{2013}", "-"), ("\u{2014}", "-"), ("\u{2015}", "-"),
            ("\u{2026}", "..."),
        ]
        for (from, to) in replacements {
            result = result.replacingOccurrences(of: from, with: to)
        }
        return result
    }

    /// So khớp chuẩn hoá với kỳ vọng: chấp nhận cả biến thể app đã cắt khoảng
    /// trắng đầu của đoạn chèn (leading space bị nuốt khi dán).
    private static func isNormalizedEqual(
        snapshotValue: NSString,
        expectedValue: NSString,
        baselineValue: NSString,
        baselineRange: CFRange,
        insertedText: String
    ) -> Bool {
        let actual = normalizedForVerify(snapshotValue as String)
        if actual == normalizedForVerify(expectedValue as String) {
            return true
        }
        if insertedText.hasPrefix(" ") {
            let trimmed = String(insertedText.drop(while: { $0 == " " }))
            let trimmedExpected = expectedAfterInsert(
                snapshotValue: baselineValue,
                snapshotRange: baselineRange,
                inserting: trimmed
            )
            if actual == normalizedForVerify(trimmedExpected.value as String) {
                return true
            }
        }
        return false
    }

    private static func sameElement(_ lhs: AXUIElement?, _ rhs: AXUIElement?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return true
        case let (lhs?, rhs?):
            return CFEqual(lhs, rhs)
        default:
            return false
        }
    }

    /// Lý do không được delivery ngay lúc này: frontmost/secure-input như
    /// `pasteBlockReason`, cộng thêm focused element phải vẫn là element đã
    /// chụp baseline (đọc lại tại chỗ). Baseline element nil (không chụp được)
    /// thì chỉ kiểm tra frontmost/secure-input.
    private static func preDeliveryBlockReason(targetPID: pid_t, baselineElement: AXUIElement?) -> String? {
        if let reason = pasteBlockReason(targetPID: targetPID) {
            return reason
        }
        guard let baselineElement else { return nil }
        guard let current = readFocusedSnapshot(targetPID: targetPID) else {
            return "focused element unreadable before delivery"
        }
        guard sameElement(current.element, baselineElement) else {
            return "focused element changed before delivery"
        }
        return nil
    }

    /// Có focused element thuộc target hay không (kể cả khi element đó thiếu
    /// value/range nên `readFocusedSnapshot` trả nil).
    private static func hasFocusedElement(targetPID: pid_t) -> Bool {
        let systemWide = AXUIElementCreateSystemWide()
        if let element = focusedElement(from: systemWide) {
            var pid: pid_t = 0
            if AXUIElementGetPid(element, &pid) == .success, pid == targetPID {
                return true
            }
        }
        let appElement = AXUIElementCreateApplication(targetPID)
        _ = AXUIElementSetMessagingTimeout(appElement, 0.25)
        if let element = focusedElement(from: appElement) {
            var pid: pid_t = 0
            if AXUIElementGetPid(element, &pid) == .success, pid == targetPID {
                return true
            }
        }
        return false
    }

    // MARK: - Context join

    /// Giá trị kỳ vọng sau khi dán: thay vùng đang chọn bằng đoạn sẽ dán, caret ngay sau đó.
    private static func expectedAfterInsert(
        snapshotValue: NSString,
        snapshotRange: CFRange,
        inserting insertedText: String
    ) -> (value: NSString, range: CFRange) {
        let replaced = snapshotValue.replacingCharacters(
            in: NSRange(location: snapshotRange.location, length: snapshotRange.length),
            with: insertedText
        )
        return (
            value: replaced as NSString,
            range: CFRange(location: snapshotRange.location + (insertedText as NSString).length, length: 0)
        )
    }

    /// Ký tự ngay trước caret theo đơn vị UTF-16 của NSString range.
    private static func previousCharacter(in value: NSString, range: CFRange) -> Character? {
        guard range.location > 0, range.location <= value.length else { return nil }
        let string = value as String
        let offset = range.location - 1
        if let utf16Index = string.utf16.index(
            string.utf16.startIndex, offsetBy: offset, limitedBy: string.utf16.endIndex
        ), let index = String.Index(utf16Index, within: string), index < string.endIndex {
            return string[index]
        }
        return value.substring(with: NSRange(location: offset, length: 1)).first
    }

    private static func escapedPrevLabel(_ char: Character) -> String {
        switch char {
        case "\n": return "\\n"
        case "\r": return "\\r"
        case "\t": return "\\t"
        default: return String(char)
        }
    }

    /// Chỉnh khoảng trắng đầu text theo ký tự ngay trước caret (xem quy tắc context join).
    private static func contextJoinAdjusted(
        _ text: String,
        value: NSString,
        range: CFRange
    ) -> String {
        guard !text.isEmpty else { return text }
        let stripped = String(text.drop(while: { $0 == " " }))
        let first = text.first
        let startsWithNewline = first == "\n" || first == "\r"
        let startPunctuation: Set<Character> = [".", ",", "!", "?", ";", ":", "%", ")"]
        let startsWithPunctuationOrNewline = startsWithNewline || startPunctuation.contains(first ?? "\0")

        if range.length > 0 || range.location == 0 {
            return stripped
        }
        guard let prevChar = previousCharacter(in: value, range: range) else {
            return stripped
        }
        if prevChar == " " || prevChar == "\t" || prevChar == "\n" || prevChar == "\r" {
            return stripped
        }
        let prevPunctuation: Set<Character> = [".", "!", "?", "…", ";", ":", ")"]
        if prevPunctuation.contains(prevChar) || startsWithPunctuationOrNewline {
            return stripped
        }
        if first == " " {
            return " " + stripped
        }
        return " " + text
    }

    // MARK: - AX read-back

    /// Đánh thức cây AX của target Chromium/Electron trước khi poll snapshot:
    /// bật `AXManualAccessibility` một lần cho mỗi pid (Helium không dựng cây
    /// từ polling thuần tuý), rồi hit-test tại vị trí chuột hiện tại để ép
    /// renderer materialize cây quanh điểm focus.
    @MainActor
    private static func wakeTargetAX(pid: pid_t, hitTestDone: inout Bool) {
        let key = stagingKey(for: pid)
        if !manualA11yKeys.contains(key) {
            let appEl = AXUIElementCreateApplication(pid)
            _ = AXUIElementSetMessagingTimeout(appEl, 0.25)
            let result = AXUIElementSetAttributeValue(
                appEl,
                "AXManualAccessibility" as CFString,
                kCFBooleanTrue
            )
            DebugLog.write("[insert] AXManualAccessibility pid=\(pid) err=\(result.rawValue)")
            // Chỉ đánh dấu khi đặt thành công: thất bại thì lần insert sau thử lại.
            if result == .success {
                manualA11yKeys.insert(key)
            }
        }
        // Hit-test tối đa một lần cho mỗi lần insert (chỉ khi snapshot đầu nil).
        guard !hitTestDone else { return }
        hitTestDone = true
        let systemWide = AXUIElementCreateSystemWide()
        _ = AXUIElementSetMessagingTimeout(systemWide, 0.25)
        let axPoint = wakeHitTestPoint(pid: pid, systemWide: systemWide)
        var hitRef: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(systemWide, Float(axPoint.x), Float(axPoint.y), &hitRef)
        DebugLog.write("[insert] axWakeHitTest err=\(status.rawValue) point=\(axPoint.x),\(axPoint.y)")
    }

    /// Điểm hit-test wake AX: ưu tiên tâm frame của focused element đích nếu
    /// biết element (frame AX đã ở toạ độ AX toàn cục, đúng cả trên màn phụ);
    /// không có element thì lấy màn hình chứa chuột và chuyển điểm AppKit của
    /// nó sang toạ độ AX toàn cục (gốc trên-trái màn primary).
    @MainActor
    private static func wakeHitTestPoint(pid: pid_t, systemWide: AXUIElement) -> CGPoint {
        if let element = focusedElement(from: systemWide) {
            var elementPID: pid_t = 0
            if AXUIElementGetPid(element, &elementPID) == .success, elementPID == pid,
               let center = axCenterPoint(of: element) {
                return center
            }
        }
        let mouse = NSEvent.mouseLocation
        let containingScreen = NSScreen.screens.first { $0.frame.contains(mouse) }
        let primaryHeight = NSScreen.screens.first { $0.frame.origin == .zero }?.frame.height
            ?? containingScreen?.frame.height
            ?? NSScreen.screens.map(\.frame.height).max()
            ?? 0
        _ = containingScreen
        return CGPoint(x: mouse.x, y: primaryHeight - mouse.y)
    }

    /// Tâm của frame element theo toạ độ AX (`AXBounds`).
    private static func axCenterPoint(of element: AXUIElement) -> CGPoint? {
        _ = AXUIElementSetMessagingTimeout(element, 0.25)
        var boundsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXBounds" as CFString, &boundsRef) == .success,
              let axValue = AccessibilityAttributeCasting.value(from: boundsRef),
              AXValueGetType(axValue) == .cgRect else { return nil }
        var bounds = CGRect.zero
        guard AXValueGetValue(axValue, .cgRect, &bounds), bounds != .zero else { return nil }
        return CGPoint(x: bounds.midX, y: bounds.midY)
    }

    /// Staging `AXEnhancedUserInterface=true` trên application element để Chromium/Electron
    /// dựng cây accessibility bất đồng bộ (~150-400ms) khi đã từ chối `AXManualAccessibility`.
    /// Chỉ đánh dấu (pid, startTime) khi đặt thành công: thất bại thì lần insert
    /// sau thử lại thay vì mất cơ hội staging cho cả vòng đời app.
    @MainActor
    private static func stageEnhancedUI(pid: pid_t) async {
        let key = stagingKey(for: pid)
        guard !enhancedUIKeys.contains(key) else { return }
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(app, 0.25)
        let err = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        DebugLog.write("[insert] AXEnhancedUserInterface pid=\(pid) err=\(err.rawValue)")
        if err == .success {
            enhancedUIKeys.insert(key)
            _ = await sleepUnlessCancelled(.milliseconds(400))
        }
    }

    /// Element đang focus đọc từ một container (system-wide, app element, hay
    /// `AXWebArea`), kèm timeout ngắn cho cả container lẫn element trả về.
    private static func focusedElement(from container: AXUIElement) -> AXUIElement? {
        _ = AXUIElementSetMessagingTimeout(container, 0.25)
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            container, kAXFocusedUIElementAttribute as CFString, &focusedRef
        ) == .success, let element = AccessibilityAttributeCasting.element(from: focusedRef) else {
            return nil
        }
        _ = AXUIElementSetMessagingTimeout(element, 0.25)
        return element
    }

    private static func role(of element: AXUIElement) -> String? {
        _ = AXUIElementSetMessagingTimeout(element, 0.25)
        var roleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXRoleAttribute as CFString, &roleRef
        ) == .success else { return nil }
        return roleRef as? String
    }

    /// Validation từng element: đúng pid đích, có `AXValue` dạng String và
    /// `AXSelectedTextRange` hợp lệ trong value. Thiếu bất kỳ điều kiện nào
    /// đều coi như chưa sẵn sàng xác minh (nil).
    private static func snapshot(
        from element: AXUIElement,
        targetPID: pid_t
    ) -> (element: AXUIElement, value: NSString, range: CFRange)? {
        _ = AXUIElementSetMessagingTimeout(element, 0.25)
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid == targetPID else { return nil }

        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &valueRef) == .success,
              let valueString = valueRef as? String else { return nil }
        let value = valueString as NSString

        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXSelectedTextRangeAttribute as CFString, &rangeRef
        ) == .success, let axValue = AccessibilityAttributeCasting.value(from: rangeRef),
              AXValueGetType(axValue) == .cfRange else { return nil }
        var range = CFRange()
        guard AXValueGetValue(axValue, .cfRange, &range) else { return nil }
        guard range.location >= 0, range.length >= 0,
              range.location + range.length <= value.length else { return nil }
        return (element: element, value: value, range: range)
    }

    /// Đọc element đang focus của app đích: thử lần lượt element qua system-wide,
    /// phần tử focus trong `AXWebArea` của nó, element qua app element, rồi phần tử
    /// focus trong `AXWebArea` của element đó — ứng viên đầu tiên qua được
    /// `snapshot(from:targetPID:)` thắng. Sai pid, thiếu attribute, hay range
    /// nằm ngoài value đều coi như chưa sẵn sàng xác minh (nil).
    private static func readFocusedSnapshot(
        targetPID: pid_t
    ) -> (element: AXUIElement, value: NSString, range: CFRange)? {
        let systemWide = AXUIElementCreateSystemWide()
        _ = AXUIElementSetMessagingTimeout(systemWide, 0.25)
        var systemElement: AXUIElement?
        if let element = focusedElement(from: systemWide) {
            systemElement = element
            if let snapshot = snapshot(from: element, targetPID: targetPID) {
                return snapshot
            }
        }
        if let systemElement, role(of: systemElement) == "AXWebArea",
           let inner = focusedElement(from: systemElement),
           let snapshot = snapshot(from: inner, targetPID: targetPID) {
            return snapshot
        }
        let appElement = AXUIElementCreateApplication(targetPID)
        _ = AXUIElementSetMessagingTimeout(appElement, 0.25)
        if let appFocused = focusedElement(from: appElement) {
            if let snapshot = snapshot(from: appFocused, targetPID: targetPID) {
                return snapshot
            }
            if role(of: appFocused) == "AXWebArea",
               let inner = focusedElement(from: appFocused),
               let snapshot = snapshot(from: inner, targetPID: targetPID) {
                return snapshot
            }
        }
        return nil
    }

    /// Menu item Paste của menu Edit trong app đích, tìm theo `AXMenuItemCmdChar`:
    /// chỉ xét trong menu Edit, item đầu có CmdChar "V"/"v" (String, so sánh
    /// không phân biệt hoa thường) hoặc NSNumber 86, modifier đúng Cmd-không
    /// (có ⌘, không ⇧/⌥/⌃) và enabled đọc được rõ ràng là true (không đọc được
    /// enabled thì coi như chưa enabled, không bấm bừa). Chromium có thể trả
    /// CmdChar dạng số, item nằm sâu một cấp trong `kAXChildren` của item, hoặc
    /// không có CmdChar — khi đó fallback theo title đã gập dấu ("paste" ưu tiên
    /// hơn "dan" ở đầu từ), vẫn chỉ trong menu Edit. AXPress lên item bypass mọi
    /// định tuyến phím/key-window nên tránh được lỗi Chromium nuốt ⌘V
    /// (VoiceInk #1000). Mỗi lần gọi ghi đúng một dòng `menuSearch`.
    private static func findEditPasteMenuItem(pid: pid_t) -> AXUIElement? {
        func isEnabled(_ item: AXUIElement) -> Bool {
            var enabledRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, kAXEnabledAttribute as CFString, &enabledRef) == .success,
                  let enabledRef,
                  let enabled = enabledRef as? NSNumber else {
                return false
            }
            return enabled.boolValue
        }
        func hasCmdOnlyModifiers(_ item: AXUIElement) -> Bool {
            var modifiersRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, "AXMenuItemCmdModifiers" as CFString, &modifiersRef) == .success,
                  let modifiersRef,
                  let modifiers = modifiersRef as? NSNumber else {
                return false
            }
            let raw = modifiers.uint64Value
            let command = CGEventFlags.maskCommand.rawValue
            let forbidden = CGEventFlags.maskShift.rawValue
                | CGEventFlags.maskAlternate.rawValue
                | CGEventFlags.maskControl.rawValue
            return raw & command != 0 && raw & forbidden == 0
        }
        func isEditMenu(_ menu: AXUIElement) -> Bool {
            guard let menuTitle = title(of: menu) else { return false }
            let folded = menuTitle.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            return folded == "edit"
                || folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                    .contains(where: { $0 == "edit" })
        }
        func title(of item: AXUIElement) -> String? {
            var titleRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &titleRef) == .success else {
                return nil
            }
            return titleRef as? String
        }
        func matchesPasteCmdChar(_ item: AXUIElement) -> Bool {
            var cmdCharRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, "AXMenuItemCmdChar" as CFString, &cmdCharRef) == .success,
                  let cmdCharRef else {
                return false
            }
            if let cmdChar = cmdCharRef as? String {
                return cmdChar.caseInsensitiveCompare("V") == .orderedSame
                    || cmdChar.caseInsensitiveCompare("v") == .orderedSame
            }
            if let cmdCharNumber = cmdCharRef as? NSNumber {
                return cmdCharNumber.intValue == 86
            }
            return false
        }
        func cappedFoundTitle(_ title: String?) -> String {
            guard let title, !title.isEmpty else { return "-" }
            return String(title.prefix(40))
        }

        let appEl = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(appEl, 0.25)
        var stage = "menubar"
        var menusCount = 0
        var itemsChecked = 0
        var foundTitleOrDash = "-"
        var result: AXUIElement?

        var menuBarRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appEl, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
           let menuBar = AccessibilityAttributeCasting.element(from: menuBarRef) {
            _ = AXUIElementSetMessagingTimeout(menuBar, 0.25)
            var menusRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &menusRef) == .success,
               let menus = menusRef as? [AXUIElement] {
                stage = "none"
                menusCount = menus.count
                var candidates: [AXUIElement] = []
                var foundEditMenu = false
                for menu in menus {
                    _ = AXUIElementSetMessagingTimeout(menu, 0.25)
                    // Chỉ tìm trong menu Edit: Paste của menu khác (nếu có
                    // trùng CmdChar) không phải hành động dán vào field.
                    guard isEditMenu(menu) else { continue }
                    foundEditMenu = true
                    var itemsRef: CFTypeRef?
                    guard AXUIElementCopyAttributeValue(menu, kAXChildrenAttribute as CFString, &itemsRef) == .success,
                          let items = itemsRef as? [AXUIElement] else {
                        continue
                    }
                    for item in items {
                        _ = AXUIElementSetMessagingTimeout(item, 0.25)
                        candidates.append(item)
                        var childrenRef: CFTypeRef?
                        if AXUIElementCopyAttributeValue(item, kAXChildrenAttribute as CFString, &childrenRef) == .success,
                           let children = childrenRef as? [AXUIElement] {
                            for child in children {
                                _ = AXUIElementSetMessagingTimeout(child, 0.25)
                                candidates.append(child)
                            }
                        }
                    }
                }
                if !foundEditMenu {
                    stage = "noEditMenu"
                }
                for candidate in candidates {
                    itemsChecked += 1
                    guard matchesPasteCmdChar(candidate), hasCmdOnlyModifiers(candidate), isEnabled(candidate) else {
                        continue
                    }
                    result = candidate
                    stage = "found"
                    foundTitleOrDash = cappedFoundTitle(title(of: candidate))
                    break
                }
                if result == nil {
                    var enabledTitled: [(item: AXUIElement, title: String, folded: String)] = []
                    for candidate in candidates where isEnabled(candidate) && hasCmdOnlyModifiers(candidate) {
                        guard let candidateTitle = title(of: candidate) else { continue }
                        let folded = candidateTitle.lowercased().folding(options: .diacriticInsensitive, locale: nil)
                        enabledTitled.append((item: candidate, title: candidateTitle, folded: folded))
                    }
                    let fallback = enabledTitled.first(where: { $0.folded.contains("paste") })
                        ?? enabledTitled.first(where: { entry in
                            entry.folded == "dan"
                                || entry.folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                                .contains(where: { $0.hasPrefix("dan") })
                        })
                    if let fallback {
                        result = fallback.item
                        stage = "found"
                        foundTitleOrDash = cappedFoundTitle(fallback.title)
                    }
                }
            } else {
                stage = "menus"
            }
        }
        DebugLog.write("[insert] menuSearch stage=\(stage) menus=\(menusCount) items=\(itemsChecked) found=\(foundTitleOrDash)")
        return result
    }

    // MARK: - Paste target

    /// Lý do chỉ copy được: chưa được cấp accessibility, hoặc không có app đích an toàn để dán.
    /// Đọc qua coordinator dùng chung (`DictationPermissions`) với checker trực tiếp,
    /// cùng ngữ nghĩa live như phép kiểm tra quyền trước đây.
    @MainActor
    private static func copyOnlyReason(targetPID: pid_t?) -> String? {
        guard DictationPermissions.shared.accessibilityGranted else { return "no accessibility trust" }
        return pasteBlockReason(targetPID: targetPID)
    }

    /// Lý do không được dán: app đích đã đổi, app trước là chính mình, hoặc đang bật secure event input.
    private static func pasteBlockReason(targetPID: pid_t?) -> String? {
        let frontmost = NSWorkspace.shared.frontmostApplication
        if let frontmost, isSelf(frontmost) {
            return "dictation-z is frontmost"
        }
        if AppzPasteboard.isSecureInputEnabled {
            return "secure event input"
        }
        guard let frontmost else { return "no frontmost app" }
        guard let targetPID else { return "no paste target" }
        if frontmost.processIdentifier != targetPID {
            return "target changed \(targetPID)->\(frontmost.processIdentifier)"
        }
        return nil
    }

    private static func isSelf(_ app: NSRunningApplication) -> Bool {
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            return true
        }
        guard let ownBundle = Bundle.main.bundleIdentifier else { return false }
        return app.bundleIdentifier == ownBundle
    }
}
