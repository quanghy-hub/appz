// swiftlint:disable file_length
import AppKit
import ApplicationServices
import AppzPasteboard
import Carbon.HIToolbox
import Foundation

// swiftlint:disable type_body_length
/// Chèn text vào app đang focus: clipboard + ⌘V rồi khôi phục clipboard.
/// Chờ modifier nhả hết trước khi ⌘V để Fn/⌥ còn giữ không biến thành phím tắt khác.
enum TextInserter {
    // swiftlint:enable type_body_length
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
    // swiftlint:disable:next cyclomatic_complexity function_body_length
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
           targetPID != ProcessInfo.processInfo.processIdentifier
        {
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
        case let .written(changeCount):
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
                    case .confirmed: confirmedToken
                    case .contains: containsToken
                    case .containsAnywhere: containsAnywhereToken
                    case .containsNormalized: containsNormalizedToken
                    case .stillInitial: "stillInitial"
                    case .mismatch: "mismatch"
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
                    case let .written(newMarker):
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
                   || preDelivery.range.length != baselineRange.length
                {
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
                       sameElement(prePress.element, baselineElement)
                    {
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
                          let keyUp = CGEvent(keyboardEventSource: eventSource, virtualKey: 9, keyDown: false)
                    else {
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
                for _ in 0 ..< 14 {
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
                let classified: String = if let status {
                    status
                } else if let lastKind {
                    token(for: lastKind)
                } else {
                    "mismatch"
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
                              baselineElement == nil || sameElement(snapshot.element, baselineElement)
                        else {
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
                           snapshot.range.length == lastStableRange?.length
                        {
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
                for _ in 0 ..< 16 {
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
                for _ in 0 ..< 16 {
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
}
