import AppKit
import ApplicationServices
import AppzPasteboard
import Carbon.HIToolbox
import Foundation

extension TextInserter {
    struct LadderConfig {
        let targetPID: pid_t
        let targetLabel: String
        let adjustedText: String
        let initialSnapshot: FocusSnapshot
        let initialExpected: (value: NSString, range: CFRange)
        let savedItems: [NSPasteboardItem]
        let initialMarker: Int
        let pasteboard: NSPasteboard
    }

    struct DeliveryBaseline {
        var value: NSString
        var range: CFRange
        var element: AXUIElement?
        var expectedValue: NSString
        var expectedRange: CFRange
        var charCount: Int?
        var valueIsStale: Bool
    }

    struct DeliveryTokens {
        let confirmed: String
        let contains: String
        let containsAnywhere: String
        let containsNormalized: String
    }

    struct UnverifiablePasteConfig {
        let targetPID: pid_t?
        let targetLabel: String
        let adjustedText: String
        let savedItems: [NSPasteboardItem]
        let marker: Int
        let pasteboard: NSPasteboard
    }

    static func deliveryTokens(for delivery: PasteDelivery) -> DeliveryTokens {
        switch delivery {
        case .menu:
            DeliveryTokens(
                confirmed: "menuConfirmed",
                contains: "menuContains",
                containsAnywhere: "menuContainsAnywhere",
                containsNormalized: "menuContainsNormalized"
            )
        case .pidPost:
            DeliveryTokens(
                confirmed: "pidPostConfirmed",
                contains: "pidPostContains",
                containsAnywhere: "pidPostContainsAnywhere",
                containsNormalized: "pidPostContainsNormalized"
            )
        case .hid:
            DeliveryTokens(
                confirmed: "hidConfirmed",
                contains: "hidContains",
                containsAnywhere: "hidContainsAnywhere",
                containsNormalized: "hidContainsNormalized"
            )
        }
    }

    static func statusToken(for kind: VerifyKind, delivery: PasteDelivery) -> String {
        let tokens = deliveryTokens(for: delivery)
        return switch kind {
        case .confirmed: tokens.confirmed
        case .contains: tokens.contains
        case .containsAnywhere: tokens.containsAnywhere
        case .containsNormalized: tokens.containsNormalized
        case .stillInitial: "stillInitial"
        case .mismatch: "mismatch"
        }
    }

    @MainActor
    static func runPreparedDeliveryLadder(_ config: LadderConfig) async -> Outcome {
        var currentMarker = config.initialMarker
        var deliveredCount = 0
        var abortedReason: String?
        var clipboardChangedExternally = false
        var verifyStatus = "stillInitial"
        let deliveries: [PasteDelivery] = [.menu, .pidPost, .hid]

        deliveryLoop: for (index, delivery) in deliveries.enumerated() {
            if index > 0 {
                switch rewriteTranscriptIfUnchanged(config: config, currentMarker: currentMarker) {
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
            guard var baseline = await buildDeliveryBaseline(delivery: delivery, config: config) else {
                continue
            }
            if let reason = await preDeliveryBlockReasonAsync(targetPID: config.targetPID, baselineElement: baseline.element) {
                DebugLog.write("[insert] delivery aborted before \(delivery): \(reason)")
                abortedReason = reason
                break deliveryLoop
            }
            baseline = await refreshBaselineIfChanged(baseline, config: config)

            let deliveryResult = await executeDelivery(delivery, config: config, baseline: &baseline)
            if let abort = deliveryResult.abortReason {
                abortedReason = abort
                break deliveryLoop
            }
            guard deliveryResult.delivered else { continue }
            deliveredCount += 1

            let pollResult = await pollVerify(delivery: delivery, config: config, baseline: baseline)
            verifyStatus = pollResult.classified
            if pollResult.matched {
                scheduleClipboardRestore(on: config.pasteboard, changeCount: currentMarker, saving: config.savedItems)
                DebugLog.write("[insert] verify=\(pollResult.classified) attempts=\(deliveredCount) target=\(config.targetLabel)")
                return .pasted
            }
            if pollResult.classified == "mismatch" {
                break deliveryLoop
            }
            if index < deliveries.count - 1 {
                let quiesce = await quiesceBeforeNextDelivery(
                    delivery: delivery,
                    config: config,
                    baseline: baseline
                )
                switch quiesce {
                case let .pasted(token):
                    scheduleClipboardRestore(on: config.pasteboard, changeCount: currentMarker, saving: config.savedItems)
                    DebugLog.write("[insert] verify=\(token) attempts=\(deliveredCount) target=\(config.targetLabel) quiesced=true")
                    return .pasted
                case let .abort(reason):
                    abortedReason = reason
                    break deliveryLoop
                case .settledUnchanged:
                    break
                }
            }
        }
        if deliveredCount == 0 {
            verifyStatus = "neverDelivered"
        }
        DebugLog.write("[insert] verify=\(verifyStatus) attempts=\(deliveredCount) target=\(config.targetLabel)")
        if clipboardChangedExternally {
            DebugLog.write("insert: clipboard changed externally, left untouched")
            return .unconfirmed
        }
        _ = keepOnClipboard(
            abortedReason.map { "aborted during ladder: \($0)" } ?? "unconfirmed paste",
            on: config.pasteboard,
            changeCount: currentMarker
        )
        return .unconfirmed
    }

    @MainActor
    private static func rewriteTranscriptIfUnchanged(
        config: LadderConfig,
        currentMarker: Int
    ) -> AppzPasteboard.WriteTextResult {
        AppzPasteboard.writeTextIfUnchanged(
            config.adjustedText,
            marker: transcriptMarker,
            expectedChangeCount: currentMarker,
            saving: config.savedItems,
            to: config.pasteboard
        )
    }

    @MainActor
    private static func buildDeliveryBaseline(
        delivery: PasteDelivery,
        config: LadderConfig
    ) async -> DeliveryBaseline? {
        if let attemptInitial = await readFocusedSnapshotAsync(targetPID: config.targetPID) {
            let expected = expectedAfterInsert(
                snapshotValue: attemptInitial.value,
                snapshotRange: attemptInitial.range,
                inserting: config.adjustedText
            )
            return DeliveryBaseline(
                value: attemptInitial.value,
                range: attemptInitial.range,
                element: attemptInitial.element,
                expectedValue: expected.value,
                expectedRange: expected.range,
                charCount: attemptInitial.charCount,
                valueIsStale: attemptInitial.valueIsStale
            )
        }
        if delivery == .menu {
            return nil
        }
        return DeliveryBaseline(
            value: config.initialSnapshot.value,
            range: config.initialSnapshot.range,
            element: config.initialSnapshot.element,
            expectedValue: config.initialExpected.value,
            expectedRange: config.initialExpected.range,
            charCount: config.initialSnapshot.charCount,
            valueIsStale: config.initialSnapshot.valueIsStale
        )
    }

    @MainActor
    private static func preDeliveryBlockReasonAsync(
        targetPID: pid_t,
        baselineElement: AXUIElement?
    ) async -> String? {
        let baseline = baselineElement.map(SendableAXElement.init)
        for attempt in 0 ..< 4 {
            let reason = await Task.detached(priority: .userInitiated) {
                preDeliveryBlockReason(targetPID: targetPID, baselineElement: baseline?.element)
            }.value
            guard reason == "focused element unreadable before delivery", attempt < 3 else {
                return reason
            }
            if await !sleepUnlessCancelled(.milliseconds(25)) {
                return reason
            }
        }
        return "focused element unreadable before delivery"
    }

    @MainActor
    private static func refreshBaselineIfChanged(
        _ baseline: DeliveryBaseline,
        config: LadderConfig
    ) async -> DeliveryBaseline {
        guard let baselineElement = baseline.element,
              let preDelivery = await readFocusedSnapshotAsync(targetPID: config.targetPID),
              sameElement(preDelivery.element, baselineElement),
              preDelivery.value != baseline.value
              || preDelivery.range.location != baseline.range.location
              || preDelivery.range.length != baseline.range.length
        else { return baseline }
        let expected = expectedAfterInsert(
            snapshotValue: preDelivery.value,
            snapshotRange: preDelivery.range,
            inserting: config.adjustedText
        )
        return DeliveryBaseline(
            value: preDelivery.value,
            range: preDelivery.range,
            element: baselineElement,
            expectedValue: expected.value,
            expectedRange: expected.range,
            charCount: preDelivery.charCount,
            valueIsStale: preDelivery.valueIsStale
        )
    }

    @discardableResult
    static func postCommandVToPid(_ pid: pid_t, context: String = "pidPostCmdV") -> Bool {
        let eventSource = CGEventSource(stateID: .combinedSessionState)
        guard let keyDown = CGEvent(keyboardEventSource: eventSource, virtualKey: 9, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: eventSource, virtualKey: 9, keyDown: false)
        else {
            DebugLog.write("[insert] \(context) failed to create events")
            return false
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.postToPid(pid)
        keyUp.postToPid(pid)
        DebugLog.write("[insert] \(context) pid=\(pid)")
        return true
    }

    @MainActor
    private static func executeDelivery(
        _ delivery: PasteDelivery,
        config: LadderConfig,
        baseline: inout DeliveryBaseline
    ) async -> (delivered: Bool, abortReason: String?) {
        switch delivery {
        case .menu:
            guard let item = await findEditPasteMenuItemAsync(pid: config.targetPID) else {
                return (false, nil)
            }
            if let reason = await preDeliveryBlockReasonAsync(targetPID: config.targetPID, baselineElement: baseline.element) {
                DebugLog.write("[insert] menuPaste aborted before press: \(reason)")
                return (false, reason)
            }
            if let baselineElement = baseline.element,
               let prePress = await readFocusedSnapshotAsync(targetPID: config.targetPID),
               sameElement(prePress.element, baselineElement)
            {
                let expected = expectedAfterInsert(
                    snapshotValue: prePress.value,
                    snapshotRange: prePress.range,
                    inserting: config.adjustedText
                )
                baseline = DeliveryBaseline(
                    value: prePress.value,
                    range: prePress.range,
                    element: baselineElement,
                    expectedValue: expected.value,
                    expectedRange: expected.range,
                    charCount: prePress.charCount,
                    valueIsStale: prePress.valueIsStale
                )
            }
            let err = AXUIElementPerformAction(item.element, kAXPressAction as CFString)
            DebugLog.write("[insert] menuPaste press err=\(err.rawValue)")
            return (err == .success, nil)
        case .pidPost:
            return (postCommandVToPid(config.targetPID), nil)
        case .hid:
            let delivered = AppzPasteboard.postCommandV()
            if !delivered {
                DebugLog.write("[insert] hid postCommandV failed to create events")
            }
            return (delivered, nil)
        }
    }

    private static func evaluateVerify(
        snapshot: FocusSnapshot,
        baseline: DeliveryBaseline,
        insertedText: String
    ) -> VerifyKind {
        // Khi `AXValue` của app đích bị cũ/cắt ngắn (Chromium/Electron Lexical),
        // xác minh qua `AXStringForRange` hoặc đồng thời `range + AXNumberOfCharacters`.
        if baseline.valueIsStale || snapshot.valueIsStale {
            let insertedLen = (insertedText as NSString).length
            let slice = stringForRange(
                CFRange(location: baseline.range.location, length: insertedLen),
                in: snapshot.element
            )
            return verifyRangeAdvance(
                baselineRange: baseline.range,
                baselineCharCount: baseline.charCount,
                afterRange: snapshot.range,
                afterCharCount: snapshot.charCount,
                insertedText: insertedText,
                sliceText: slice
            )
        }
        return classifyVerify(VerifyContext(
            snapshotValue: snapshot.value,
            snapshotRange: snapshot.range,
            baselineValue: baseline.value,
            baselineRange: baseline.range,
            expectedValue: baseline.expectedValue,
            expectedRange: baseline.expectedRange,
            insertedText: insertedText
        ))
    }

    @MainActor
    private static func pollVerify(
        delivery: PasteDelivery,
        config: LadderConfig,
        baseline: DeliveryBaseline
    ) async -> (matched: Bool, classified: String) {
        var status: String?
        var lastKind: VerifyKind?
        var lastMismatchSnapshot: FocusSnapshot?
        for _ in 0 ..< 14 {
            if await !sleepUnlessCancelled(.milliseconds(50)) { break }
            guard let snapshot = await readFocusedSnapshotAsync(targetPID: config.targetPID) else { continue }
            if let baselineElement = baseline.element, !sameElement(snapshot.element, baselineElement) { continue }
            let kind = evaluateVerify(snapshot: snapshot, baseline: baseline, insertedText: config.adjustedText)
            lastKind = kind
            switch kind {
            case .confirmed, .contains, .containsAnywhere, .containsNormalized:
                status = statusToken(for: kind, delivery: delivery)
            case .mismatch:
                lastMismatchSnapshot = snapshot
            case .stillInitial:
                break
            }
            if status != nil { break }
        }
        let classified = status ?? lastKind.map { statusToken(for: $0, delivery: delivery) } ?? "unreadable"
        if status == nil, classified == "mismatch", let snap = lastMismatchSnapshot {
            DebugLog.write(
                "[insert] mismatchDiag stale=\(baseline.valueIsStale)/\(snap.valueIsStale) "
                    + "baseLen=\(baseline.value.length) actualLen=\(snap.value.length) "
                    + "expLen=\(baseline.expectedValue.length) "
                    + "baseC=\(baseline.charCount ?? -1) actualC=\(snap.charCount ?? -1) "
                    + "baseR=\(baseline.range.location):\(baseline.range.length) "
                    + "actualR=\(snap.range.location):\(snap.range.length) "
                    + "expR=\(baseline.expectedRange.location):\(baseline.expectedRange.length) "
                    + "insLen=\((config.adjustedText as NSString).length)"
            )
        }
        return (status != nil, classified)
    }

    private enum QuiesceOutcome {
        case pasted(String)
        case abort(String)
        case settledUnchanged
    }

    @MainActor
    private static func quiesceBeforeNextDelivery(
        delivery: PasteDelivery,
        config: LadderConfig,
        baseline: DeliveryBaseline
    ) async -> QuiesceOutcome {
        var stableReads = 0
        var lastStableValue: NSString?
        var lastStableRange: CFRange?
        var quiesceReads = 0
        while quiesceReads < 12, stableReads < 3 {
            if await !sleepUnlessCancelled(.milliseconds(50)) { break }
            quiesceReads += 1
            guard let snapshot = await readFocusedSnapshotAsync(targetPID: config.targetPID),
                  baseline.element == nil || sameElement(snapshot.element, baseline.element)
            else {
                stableReads = 0
                lastStableValue = nil
                lastStableRange = nil
                continue
            }
            let kind = evaluateVerify(snapshot: snapshot, baseline: baseline, insertedText: config.adjustedText)
            switch kind {
            case .confirmed, .contains, .containsAnywhere, .containsNormalized:
                return .pasted(statusToken(for: kind, delivery: delivery))
            case .mismatch:
                DebugLog.write("[insert] quiesce conflicting change, abort ladder")
                return .abort("focused field changed during quiesce")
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
        return .settledUnchanged
    }

    @MainActor
    static func runUnverifiablePaste(_ config: UnverifiablePasteConfig) async -> Outcome {
        let targetPID = config.targetPID
        let targetLabel = config.targetLabel
        let adjustedText = config.adjustedText
        let savedItems = config.savedItems
        let marker = config.marker
        let pasteboard = config.pasteboard
        var containsAfterFirstPaste = false
        var readableAbsentOnFirstPaste = false
        if let targetPID {
            var sawReadableSnapshot = false
            for _ in 0 ..< 16 {
                if await !sleepUnlessCancelled(.milliseconds(50)) { break }
                guard let snapshot = await readFocusedSnapshotAsync(targetPID: targetPID) else { continue }
                sawReadableSnapshot = true
                if unverifiableMatches(adjustedText, in: snapshot.value as String) {
                    containsAfterFirstPaste = true
                    break
                }
            }
            readableAbsentOnFirstPaste = sawReadableSnapshot && !containsAfterFirstPaste
        }
        if containsAfterFirstPaste {
            scheduleClipboardRestore(on: pasteboard, changeCount: marker, saving: savedItems)
            DebugLog.write("[insert] verify=unverifiableContains target=\(targetLabel)")
            return .pasted
        }
        guard readableAbsentOnFirstPaste else {
            _ = keepOnClipboard("unverifiable paste (never readable)", on: pasteboard, changeCount: marker)
            DebugLog.write("[insert] verify=unverifiableFinal target=\(targetLabel)")
            return .unconfirmed
        }
        if let reason = pasteBlockReason(targetPID: targetPID) {
            _ = keepOnClipboard("aborted before repost: \(reason)", on: pasteboard, changeCount: marker)
            DebugLog.write("[insert] verify=stillMissing target=\(targetLabel) abort=\(reason)")
            return .unconfirmed
        }
        if !AppzPasteboard.postCommandV() {
            DebugLog.write("[insert] unverifiable repost postCommandV failed to create events")
        }
        var containsAfterRepost = false
        if let targetPID {
            for _ in 0 ..< 16 {
                if await !sleepUnlessCancelled(.milliseconds(50)) { break }
                guard let snapshot = await readFocusedSnapshotAsync(targetPID: targetPID) else { continue }
                if unverifiableMatches(adjustedText, in: snapshot.value as String) {
                    containsAfterRepost = true
                    break
                }
            }
        }
        if containsAfterRepost {
            scheduleClipboardRestore(on: pasteboard, changeCount: marker, saving: savedItems)
            DebugLog.write("[insert] verify=repostContains target=\(targetLabel)")
            return .pasted
        }
        _ = keepOnClipboard("unconfirmed paste after retry", on: pasteboard, changeCount: marker)
        DebugLog.write("[insert] verify=stillMissing target=\(targetLabel)")
        return .unconfirmed
    }
}
