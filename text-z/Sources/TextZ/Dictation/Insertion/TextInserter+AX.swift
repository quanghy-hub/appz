import AppKit
import ApplicationServices
import AppzPasteboard
import Carbon.HIToolbox
import Foundation

extension TextInserter {
    /// Wrapper để truyền `AXUIElement` (CF handle bất biến, thread-safe) qua boundary async.
    struct SendableAXElement: @unchecked Sendable {
        let element: AXUIElement
    }

    struct FocusSnapshot: @unchecked Sendable {
        let element: AXUIElement
        let value: NSString
        let range: CFRange
        /// Số ký tự tổng (UTF-16) đọc qua `AXNumberOfCharacters` nếu có.
        let charCount: Int?
        /// True khi `AXValue` của app đích bị cũ/ngắn hơn `range` (Chromium/Electron Lexical).
        let valueIsStale: Bool

        init(
            element: AXUIElement,
            value: NSString,
            range: CFRange,
            charCount: Int? = nil,
            valueIsStale: Bool = false
        ) {
            self.element = element
            self.value = value
            self.range = range
            self.charCount = charCount
            self.valueIsStale = valueIsStale
        }
    }

    struct VerifyContext {
        let snapshotValue: NSString
        let snapshotRange: CFRange
        let baselineValue: NSString
        let baselineRange: CFRange
        let expectedValue: NSString
        let expectedRange: CFRange
        let insertedText: String
    }

    /// Phân loại snapshot đọc lại so với baseline chụp ngay trước delivery.
    /// Mọi success đều đòi hỏi text có nghĩa (sau trim không rỗng) và field
    /// thật sự thay đổi so với baseline — text đã có sẵn từ trước trong field
    /// không được tính là dán thành công. Value giữ nguyên nhưng caret/range
    /// trôi là `stillInitial` (thử lại được); value thay đổi theo hướng xung
    /// đột (không khớp kỳ vọng theo bất kỳ cách nào) mới là `mismatch`.
    static func classifyVerify(_ context: VerifyContext) -> VerifyKind {
        let snapshotValue = context.snapshotValue
        let snapshotRange = context.snapshotRange
        let baselineValue = context.baselineValue
        let baselineRange = context.baselineRange
        let expectedValue = context.expectedValue
        let expectedRange = context.expectedRange
        let insertedText = context.insertedText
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
           snapshotRange.length == expectedRange.length
        {
            return .confirmed
        }
        if changed,
           baselineRange.location >= 0, baselineRange.location <= snapshotValue.length,
           snapshotValue.substring(from: baselineRange.location).hasPrefix(insertedText)
        {
            return .contains
        }
        if changed,
           normalizedForVerify(snapshotValue as String) != normalizedForVerify(baselineValue as String),
           isNormalizedEqual(
               snapshotValue: snapshotValue,
               expectedValue: expectedValue,
               baselineValue: baselineValue,
               baselineRange: baselineRange,
               insertedText: insertedText
           )
        {
            return .containsNormalized
        }
        if valueChanged,
           (snapshotValue as String).contains(insertedText),
           !(baselineValue as String).contains(insertedText)
        {
            return .containsAnywhere
        }
        if !valueChanged {
            return .stillInitial
        }
        return .mismatch
    }

    /// Chuẩn hoá cho phép so khớp sau khi app đích biến đổi text bất đồng bộ:
    /// dấu câu thông minh (smart quotes/dashes/ellipsis) về dạng thẳng/thường.
    static func normalizedForVerify(_ text: String) -> String {
        var result = text
        let replacements: [(String, String)] = [
            ("\u{2018}", "'"), ("\u{2019}", "'"),
            ("\u{201C}", "\""), ("\u{201D}", "\""),
            ("\u{201A}", ","), ("\u{201E}", "\""),
            ("\u{2013}", "-"), ("\u{2014}", "-"), ("\u{2015}", "-"),
            ("\u{2026}", "...")
        ]
        for (from, to) in replacements {
            result = result.replacingOccurrences(of: from, with: to)
        }
        return result
    }

    /// Kiểm tra nhánh unverifiable có chứa text vừa dán hay không (chấp nhận cả chuẩn hoá dấu câu).
    /// Text rỗng/toàn khoảng trắng luôn trả `false`.
    static func unverifiableMatches(_ adjustedText: String, in snapshotString: String) -> Bool {
        guard !adjustedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        if snapshotString.contains(adjustedText) {
            return true
        }
        let normalizedTarget = normalizedForVerify(adjustedText)
        return normalizedForVerify(snapshotString).contains(normalizedTarget)
    }

    static func readFocusedSnapshotAsync(targetPID: pid_t) async -> FocusSnapshot? {
        await Task.detached(priority: .userInitiated) {
            readFocusedSnapshot(targetPID: targetPID)
        }.value
    }

    static func hasFocusedElementAsync(targetPID: pid_t) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            hasFocusedElement(targetPID: targetPID)
        }.value
    }

    static func findEditPasteMenuItemAsync(pid: pid_t) async -> SendableAXElement? {
        await Task.detached(priority: .userInitiated) {
            findEditPasteMenuItem(pid: pid).map(SendableAXElement.init)
        }.value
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

    static func sameElement(_ lhs: AXUIElement?, _ rhs: AXUIElement?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            true
        case let (lhs?, rhs?):
            CFEqual(lhs, rhs)
        default:
            false
        }
    }

    /// Lý do không được delivery ngay lúc này: frontmost/secure-input như
    /// `pasteBlockReason`, cộng thêm focused element phải vẫn là element đã
    /// chụp baseline (đọc lại tại chỗ). Baseline element nil (không chụp được)
    /// thì chỉ kiểm tra frontmost/secure-input.
    static func preDeliveryBlockReason(targetPID: pid_t, baselineElement: AXUIElement?) -> String? {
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
    static func hasFocusedElement(targetPID: pid_t) -> Bool {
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
    /// Khi `snapshotRange` vượt quá `snapshotValue.length` (do `AXValue` cũ của Electron),
    /// chỉ tính `range` kỳ vọng để tránh ném `NSRangeException`.
    static func expectedAfterInsert(
        snapshotValue: NSString,
        snapshotRange: CFRange,
        inserting insertedText: String
    ) -> (value: NSString, range: CFRange) {
        let insertedLength = (insertedText as NSString).length
        guard snapshotRange.location >= 0,
              snapshotRange.length >= 0,
              snapshotRange.location + snapshotRange.length <= snapshotValue.length
        else {
            return (
                value: snapshotValue,
                range: CFRange(location: snapshotRange.location + insertedLength, length: 0)
            )
        }
        let replaced = snapshotValue.replacingCharacters(
            in: NSRange(location: snapshotRange.location, length: snapshotRange.length),
            with: insertedText
        )
        return (
            value: replaced as NSString,
            range: CFRange(location: snapshotRange.location + insertedLength, length: 0)
        )
    }

    /// Ký tự ngay trước caret theo đơn vị UTF-16 của NSString range.
    static func previousCharacter(in value: NSString, range: CFRange) -> Character? {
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

    static func escapedPrevLabel(_ char: Character) -> String {
        switch char {
        case "\n": "\\n"
        case "\r": "\\r"
        case "\t": "\\t"
        default: String(char)
        }
    }

    /// Chỉnh khoảng trắng đầu text theo ký tự ngay trước caret (xem quy tắc context join).
    static func contextJoinAdjusted(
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
    static func wakeTargetAX(pid: pid_t, hitTestDone: inout Bool) {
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
               let center = axCenterPoint(of: element)
            {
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

    /// Element đang focus đọc từ một container (system-wide, app element, hay
    /// `AXWebArea`), kèm timeout ngắn cho cả container lẫn element trả về.
    static func focusedElement(from container: AXUIElement) -> AXUIElement? {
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

    static func role(of element: AXUIElement) -> String? {
        _ = AXUIElementSetMessagingTimeout(element, 0.25)
        var roleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXRoleAttribute as CFString, &roleRef
        ) == .success else { return nil }
        return roleRef as? String
    }

    /// Validation từng element: đúng pid đích, có `AXValue` dạng String và
    /// `AXSelectedTextRange` hợp lệ. Nếu `AXValue` bị cũ/ngắn hơn `range`
    /// (Chromium/Electron), thử đọc text sống qua `AXStringForRange`, hoặc đánh
    /// dấu `valueIsStale` khi có `AXNumberOfCharacters` khớp để xác minh chặt chẽ.
    static func snapshot(
        from element: AXUIElement,
        targetPID: pid_t
    ) -> FocusSnapshot? {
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
        guard AXValueGetValue(axValue, .cfRange, &range),
              range.location >= 0, range.length >= 0 else { return nil }
        let charCount = numberOfCharacters(of: element)
        if range.location + range.length <= value.length {
            return FocusSnapshot(element: element, value: value, range: range, charCount: charCount)
        }
        if let liveFull = readLiveFullText(of: element, covering: range) {
            return FocusSnapshot(element: element, value: liveFull, range: range, charCount: liveFull.length)
        }
        return FocusSnapshot(
            element: element,
            value: value,
            range: range,
            charCount: charCount,
            valueIsStale: true
        )
    }

    /// Đọc element đang focus của app đích: thử lần lượt element qua system-wide,
    /// phần tử focus trong `AXWebArea` của nó, element qua app element, rồi phần tử
    /// focus trong `AXWebArea` của element đó — ứng viên đầu tiên qua được
    /// `snapshot(from:targetPID:)` thắng. Sai pid, thiếu attribute, hay range
    /// nằm ngoài value đều coi như chưa sẵn sàng xác minh (nil).
    static func readFocusedSnapshot(
        targetPID: pid_t
    ) -> FocusSnapshot? {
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
           let snapshot = snapshot(from: inner, targetPID: targetPID)
        {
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
               let snapshot = snapshot(from: inner, targetPID: targetPID)
            {
                return snapshot
            }
        }
        return nil
    }
}
