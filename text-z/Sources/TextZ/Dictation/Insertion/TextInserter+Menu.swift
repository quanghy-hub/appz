import AppKit
import ApplicationServices
import AppzPasteboard
import Carbon.HIToolbox
import Foundation

extension TextInserter {
    // MARK: - Outcomes

    /// Đường chỉ copy: ghi transcript ngay (kèm snapshot cũ) rồi hẹn xoá sau `cleanupDelay`.
    @MainActor
    static func copyOnlyBeforePaste(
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

    static func copyOnly(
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
        case let .written(changeCount):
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

    static func keepOnClipboard(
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
    static func scheduleClipboardRestore(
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

    private struct MenuCandidate {
        let item: AXUIElement
        let title: String
        let folded: String
    }

    /// Kiểm tra `AXMenuItemCmdModifiers` đúng nghĩa Command-only theo `HIServices/AXAttributeConstants.h`:
    /// `kAXMenuItemModifierNone (0)` = chỉ ⌘; bit 0/1/2/3 lần lượt là Shift/Option/Control/NoCommand.
    static func isCmdOnlyMenuModifier(_ raw: UInt64) -> Bool {
        raw == 0
    }

    // swiftlint:disable function_body_length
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
    static func findEditPasteMenuItem(pid: pid_t) -> AXUIElement? {
        func isEnabled(_ item: AXUIElement) -> Bool {
            var enabledRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, kAXEnabledAttribute as CFString, &enabledRef) == .success,
                  let enabledRef,
                  let enabled = enabledRef as? NSNumber
            else {
                return false
            }
            return enabled.boolValue
        }
        func hasCmdOnlyModifiers(_ item: AXUIElement) -> Bool {
            var modifiersRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, kAXMenuItemCmdModifiersAttribute as CFString, &modifiersRef) == .success,
                  let modifiersRef,
                  let modifiers = modifiersRef as? NSNumber
            else {
                return false
            }
            return isCmdOnlyMenuModifier(modifiers.uint64Value)
        }
        func isEditMenu(_ menu: AXUIElement) -> Bool {
            guard let menuTitle = title(of: menu) else { return false }
            let folded = menuTitle.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            if folded == "edit" || folded == "sua" { return true }
            return folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .contains(where: { $0 == "edit" || $0 == "sua" })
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
                  let cmdCharRef
            else {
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
           let menuBar = AccessibilityAttributeCasting.element(from: menuBarRef)
        {
            _ = AXUIElementSetMessagingTimeout(menuBar, 0.25)
            var menusRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &menusRef) == .success,
               let menus = menusRef as? [AXUIElement]
            {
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
                          let items = itemsRef as? [AXUIElement]
                    else {
                        continue
                    }
                    for item in items {
                        _ = AXUIElementSetMessagingTimeout(item, 0.25)
                        candidates.append(item)
                        var childrenRef: CFTypeRef?
                        if AXUIElementCopyAttributeValue(item, kAXChildrenAttribute as CFString, &childrenRef) == .success,
                           let children = childrenRef as? [AXUIElement]
                        {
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
                    var enabledTitled: [MenuCandidate] = []
                    for candidate in candidates where isEnabled(candidate) && hasCmdOnlyModifiers(candidate) {
                        guard let candidateTitle = title(of: candidate) else { continue }
                        let folded = candidateTitle.lowercased().folding(options: .diacriticInsensitive, locale: nil)
                        enabledTitled.append(MenuCandidate(item: candidate, title: candidateTitle, folded: folded))
                    }
                    // Ưu tiên khớp chính xác "paste" / "dan" (bỏ qua "Paste and Match Style" /
                    // "Dán và khớp định dạng") trước fallback lỏng.
                    let isStyledVariant: (String) -> Bool = { folded in
                        folded.contains("match style") || folded.contains("without formatting")
                            || folded.contains("dinh dang") || folded.contains("kieu")
                    }
                    let fallback = enabledTitled.first(where: { $0.folded == "paste" || $0.folded == "dan" })
                        ?? enabledTitled.first(where: { $0.folded.contains("paste") && !isStyledVariant($0.folded) })
                        ?? enabledTitled.first(where: { entry in
                            !isStyledVariant(entry.folded)
                                && entry.folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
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

    // swiftlint:enable function_body_length

    // MARK: - Paste target

    /// Lý do chỉ copy được: chưa được cấp accessibility, hoặc không có app đích an toàn để dán.
    /// Đọc qua coordinator dùng chung (`DictationPermissions`) với checker trực tiếp,
    /// cùng ngữ nghĩa live như phép kiểm tra quyền trước đây.
    @MainActor
    static func copyOnlyReason(targetPID: pid_t?) -> String? {
        guard DictationPermissions.shared.accessibilityGranted else { return "no accessibility trust" }
        return pasteBlockReason(targetPID: targetPID)
    }

    /// Lý do không được dán: app đích đã đổi, app trước là chính mình, hoặc đang bật secure event input.
    static func pasteBlockReason(targetPID: pid_t?) -> String? {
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
