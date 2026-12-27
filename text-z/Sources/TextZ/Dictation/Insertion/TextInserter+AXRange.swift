import ApplicationServices
import Foundation

extension TextInserter {
    /// Đọc độ dài tổng ký tự (UTF-16) của element qua `AXNumberOfCharacters` nếu có.
    static func numberOfCharacters(of element: AXUIElement) -> Int? {
        _ = AXUIElementSetMessagingTimeout(element, 0.25)
        var countRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXNumberOfCharactersAttribute as CFString, &countRef
        ) == .success, let number = countRef as? NSNumber else {
            return nil
        }
        let count = number.intValue
        return count >= 0 ? count : nil
    }

    /// Đọc chuỗi con qua `AXStringForRange` (bỏ qua cache `AXValue` cũ của Chromium/Electron Lexical).
    static func stringForRange(_ range: CFRange, in element: AXUIElement) -> String? {
        guard range.location >= 0, range.length >= 0 else { return nil }
        _ = AXUIElementSetMessagingTimeout(element, 0.25)
        var mutableRange = range
        guard let axRange = AXValueCreate(.cfRange, &mutableRange) else { return nil }
        var resultRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXStringForRangeParameterizedAttribute as CFString,
            axRange,
            &resultRef
        ) == .success, let text = resultRef as? String else {
            return nil
        }
        return text
    }

    /// Đọc toàn bộ text sống khi `AXValue` bị cũ/cắt ngắn (`range > value.length`).
    /// Trả `nil` nếu app không hỗ trợ `AXNumberOfCharacters`/`AXStringForRange` hoặc chuỗi trả về quá ngắn.
    static func readLiveFullText(of element: AXUIElement, covering range: CFRange) -> NSString? {
        guard range.location >= 0, range.length >= 0,
              let total = numberOfCharacters(of: element),
              total >= range.location, range.length <= total - range.location,
              let full = stringForRange(CFRange(location: 0, length: total), in: element)
        else { return nil }
        let nsFull = full as NSString
        guard nsFull.length >= range.location, range.length <= nsFull.length - range.location else { return nil }
        return nsFull
    }

    struct RangeAdvanceContext {
        let baselineRange: CFRange
        let baselineCharCount: Int?
        let afterRange: CFRange
        let afterCharCount: Int?
        let insertedText: String
        let sliceText: String?
    }

    /// Xác minh chặt chẽ khi `AXValue` của app đích bị đóng băng (Chromium/Electron):
    /// 1) Ưu tiên so khớp chính xác chuỗi vừa chèn đọc qua `AXStringForRange`.
    /// 2) Nếu `AXStringForRange` không khả dụng, chỉ xác nhận khi CẢ `range` (caret)
    ///    LẪN `AXNumberOfCharacters` đều tăng đúng bằng độ dài UTF-16 của đoạn chèn.
    /// (Di chuyển phím mũi tên không đổi `charCount`; dán lỗi không đổi cả hai.)
    static func verifyRangeAdvance(_ context: RangeAdvanceContext) -> VerifyKind {
        let baselineRange = context.baselineRange
        let baselineCharCount = context.baselineCharCount
        let afterRange = context.afterRange
        let afterCharCount = context.afterCharCount
        let insertedText = context.insertedText
        let sliceText = context.sliceText
        let insertedLength = (insertedText as NSString).length
        let meaningful = !insertedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard meaningful else {
            return afterRange.location != baselineRange.location || afterRange.length != baselineRange.length
                ? .mismatch : .stillInitial
        }
        let expectedLocation = baselineRange.location + insertedLength
        if let sliceText {
            if sliceText == insertedText {
                return .confirmed
            }
            if normalizedForVerify(sliceText) == normalizedForVerify(insertedText) {
                return .containsNormalized
            }
        }
        let rangeUnchanged = afterRange.location == baselineRange.location
            && afterRange.length == baselineRange.length
        let charCountUnchanged = baselineCharCount == nil || afterCharCount == nil || afterCharCount == baselineCharCount
        if rangeUnchanged, charCountUnchanged {
            return .stillInitial
        }
        guard let baselineCharCount, let afterCharCount else {
            return .mismatch
        }
        let expectedCharCount = baselineCharCount + insertedLength - baselineRange.length
        if afterRange.location == expectedLocation,
           afterRange.length == 0,
           afterCharCount == expectedCharCount
        {
            return .confirmed
        }
        return .mismatch
    }

    static func evaluateVerify(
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
            return verifyRangeAdvance(RangeAdvanceContext(
                baselineRange: baseline.range,
                baselineCharCount: baseline.charCount,
                afterRange: snapshot.range,
                afterCharCount: snapshot.charCount,
                insertedText: insertedText,
                sliceText: slice
            ))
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

    /// Tâm của frame element theo toạ độ AX (`AXBounds`).
    static func axCenterPoint(of element: AXUIElement) -> CGPoint? {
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
    /// Trả `true` khi vừa đặt thành công ở lượt này.
    @MainActor
    @discardableResult
    static func stageEnhancedUI(pid: pid_t) async -> Bool {
        let key = stagingKey(for: pid)
        guard !enhancedUIKeys.contains(key) else { return false }
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(app, 0.25)
        let err = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        DebugLog.write("[insert] AXEnhancedUserInterface pid=\(pid) err=\(err.rawValue)")
        if err == .success {
            enhancedUIKeys.insert(key)
            _ = await sleepUnlessCancelled(.milliseconds(400))
            return true
        }
        return false
    }

    static func diagnoseFocusedElementAsync(targetPID: pid_t) async -> String {
        await Task.detached(priority: .userInitiated) {
            diagnoseFocusedElement(targetPID: targetPID)
        }.value
    }

    /// Tóm tắt metadata AX (KHÔNG ghi nội dung text) để biết vì sao `readFocusedSnapshot` trả nil.
    static func diagnoseFocusedElement(targetPID: pid_t) -> String {
        let systemWide = AXUIElementCreateSystemWide()
        let appElement = AXUIElementCreateApplication(targetPID)
        let candidate = focusedElement(from: systemWide) ?? focusedElement(from: appElement)
        guard let element = candidate else { return "diag=noFocused" }
        _ = AXUIElementSetMessagingTimeout(element, 0.25)
        var pid: pid_t = 0
        let pidErr = AXUIElementGetPid(element, &pid)
        let elRole = role(of: element) ?? "nil"
        var valueRef: CFTypeRef?
        let valErr = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &valueRef)
        let valLen = (valueRef as? String).map { ($0 as NSString).length } ?? -1
        var rangeRef: CFTypeRef?
        let rangeErr = AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef)
        var rangeDesc = "none"
        if rangeErr == .success,
           let axVal = AccessibilityAttributeCasting.value(from: rangeRef),
           AXValueGetType(axVal) == .cfRange
        {
            var range = CFRange()
            if AXValueGetValue(axVal, .cfRange, &range) {
                rangeDesc = "\(range.location):\(range.length)"
            }
        }
        let charCount = numberOfCharacters(of: element) ?? -1
        var summary = "diag=pid:\(pid)(ok:\(pidErr == .success && pid == targetPID)) role:\(elRole) "
            + "valErr:\(valErr.rawValue) valLen:\(valLen) chars:\(charCount) "
            + "rangeErr:\(rangeErr.rawValue) range:\(rangeDesc)"
        if pid != targetPID, let appEl = focusedElement(from: appElement) {
            let appRole = role(of: appEl) ?? "nil"
            let appChars = numberOfCharacters(of: appEl) ?? -1
            summary += " appRole:\(appRole) appChars:\(appChars)"
        }
        return summary
    }
}
