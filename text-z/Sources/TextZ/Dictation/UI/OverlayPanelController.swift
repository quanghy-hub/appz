import AppKit
import AppzUI
import QuartzCore
import SwiftUI

/// Panel nổi dưới đáy màn hình, không cướp focus. Nhận chuột khi đang nghe (sửa chữ), kết quả hoặc lỗi.
@MainActor
final class OverlayController {
    private let model = OverlayModel()
    private let panel: KeyableFloatingPanel
    private let hostingView: DraggableOverlayHostingView<OverlayView>
    /// Chiều cao ô chữ một dòng lúc khởi tạo; mốc để suy ra chrome quanh ô chữ.
    private static let initialTextAreaHeight: CGFloat = 28
    /// Chiều cao panel tối đa khi chữ dài: quá mốc này text view tự cuộn.
    private static let maximumPanelHeight: CGFloat = 340
    /// Chiều cao panel lúc mới hiện ở trạng thái đang nghe, đo ở setup (fitting không buộc chiều cao).
    private let initialPanelHeight: CGFloat
    /// Phần chiều cao ngoài ô chữ (tiêu đề, hàng điều khiển, padding): initialPanelHeight - ô chữ ban đầu.
    private let chromeHeight: CGFloat
    /// Token observer đổi thông số màn hình; `nonisolated(unsafe)` để `deinit` (nonisolated) gỡ được.
    private nonisolated(unsafe) var screenObserver: NSObjectProtocol?
    /// Token các local monitor kéo panel bằng chuột; `nonisolated(unsafe)` để `deinit` gỡ được như `screenObserver`.
    private nonisolated(unsafe) var dragMonitors: [Any] = []
    /// Vị trí chuột (screen tọa độ) lúc bắt đầu kéo; `nil` khi không kéo.
    private var dragStartMouse: CGPoint?
    /// Góc trái-dưới của panel lúc bắt đầu kéo.
    private var dragStartOrigin: NSPoint?
    /// Đã vượt ngưỡng 4pt để coi là kéo (không phải click lên control).
    private var dragMoved = false
    private enum OriginKey {
        static let x = "dictationOverlayOriginX"
        static let y = "dictationOverlayOriginY"
    }

    /// Góc trái-dưới sau lần kéo gần nhất: lưu trong UserDefaults để giữ nguyên qua các lần restart app.
    private var lastDraggedOrigin: NSPoint?

    init() {
        if UserDefaults.standard.object(forKey: OriginKey.x) != nil,
           UserDefaults.standard.object(forKey: OriginKey.y) != nil
        {
            lastDraggedOrigin = NSPoint(
                x: UserDefaults.standard.double(forKey: OriginKey.x),
                y: UserDefaults.standard.double(forKey: OriginKey.y)
            )
        }
        // Đo chiều cao tự nhiên của thẻ `.listening` mở rộng (có text) bằng view không buộc `panelHeight`,
        // rồi suy ra chrome để từ chiều cao chữ suy ngược ra chiều cao panel (tránh đo nhầm capsule rỗng 48pt).
        model.show(state: .listening, title: L10n.string("dictation.overlay.accessibility.listening"), text: "x", tint: .red)
        let probeView = NSHostingView(rootView: OverlayView(model: model, bindsPanelHeight: false))
        probeView.frame = NSRect(x: 0, y: 0, width: AppzPanelMetrics.overlayWidth, height: 0)
        probeView.layoutSubtreeIfNeeded()
        let capturedInitialHeight = max(AppzPanelMetrics.overlayMinimumHeight, probeView.fittingSize.height)
        initialPanelHeight = capturedInitialHeight
        chromeHeight = capturedInitialHeight - Self.initialTextAreaHeight
        model.panelHeight = capturedInitialHeight
        model.transcriptHeight = Self.initialTextAreaHeight
        model.hide()

        let hostingView = DraggableOverlayHostingView(rootView: OverlayView(model: model))
        self.hostingView = hostingView
        panel = KeyableFloatingPanel(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: AppzPanelMetrics.overlayWidth,
                height: AppzPanelMetrics.overlayMinimumHeight
            ),
            enableOutsideClickDismiss: false
        )
        panel.hasShadow = true
        // Kéo tay qua local monitor (xem `handlePanelMouse`): SwiftUI leaf view thắng hit-test
        // và `mouseDownCanMoveWindow` của hosting view không kéo được, nên tắt auto-drag để tránh kép.
        panel.isMovableByWindowBackground = false
        panel.contentView = hostingView
        panel.onDismiss = { [weak self] in self?.hide() }
        model.onDismiss = { [weak self] in self?.hide() }
        model.onTranscriptHeightChange = { [weak self] textHeight in self?.handleTranscriptHeightChange(textHeight) }
        applyMousePolicy(for: model.state)
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshLayout() }
        }
        // Monitor cục bộ: quan sát để kéo panel; chỉ nuốt mouseUp khi cú kéo bắt đầu trên control
        // (đã dời panel quá 4pt) để control không bị kích hoạt ở vị trí chuột mới. Click thường
        // không kéo thì event đi qua nguyên vẹn.
        if let dragMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            guard Thread.isMainThread else { return event }
            let consumed = MainActor.assumeIsolated { [weak self] in self?.handlePanelMouse(event) ?? false }
            return consumed ? nil : event
        } {
            dragMonitors.append(dragMonitor)
        }
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        for dragMonitor in dragMonitors {
            NSEvent.removeMonitor(dragMonitor)
        }
    }

    /// Buffer đã sửa tay của user (chỉ khi đã sửa); rỗng khi chưa sửa để controller đi đường engine thường.
    var editedText: String {
        model.isEdited ? model.text : ""
    }

    var isEdited: Bool {
        model.isEdited
    }

    /// Phần đã commit của lượt hiện tại để controller ráp chữ cuối khi chốt.
    var committedText: String {
        model.committedText
    }

    var commitBaseline: String {
        model.commitBaseline
    }

    func commitCurrentText() {
        model.commit()
    }

    var currentText: String { model.text }

    func resetAfterTickInsert() {
        model.resetAfterTickInsert()
    }

    var tickBaselineActive: Bool {
        model.tickBaselineActive
    }

    func invalidateTickBaseline() {
        model.invalidateTickBaseline()
    }

    func restoreTextIfEmpty(_ snapshot: String) {
        model.restoreTextIfEmpty(snapshot)
    }

    func beginNewSegment() {
        model.newSegment()
    }

    func setEngineName(_ name: String) {
        model.setEngineName(name)
    }

    func setPaused(_ paused: Bool) {
        model.setPaused(paused)
    }

    func setMicLevel(_ level: Float) {
        model.setMicLevel(level)
    }

    func setControlActions(pause: @escaping () -> Void, commit: @escaping () -> Void, cancel: @escaping () -> Void) {
        model.onPause = pause
        model.onCommit = commit
        model.onCancel = cancel
    }

    func setPasteAction(_ paste: @escaping () -> Void) {
        model.onPaste = paste
    }

    func showListening(engine: String?) {
        model.resetForSession()
        model.show(state: .listening, title: engine ?? L10n.string("dictation.overlay.accessibility.listening"), text: "", tint: .red)
        model.panelHeight = initialPanelHeight
        model.transcriptHeight = Self.initialTextAreaHeight
        model.setEngineName(engine ?? "")
        present()
    }

    /// Text stream về theo từng mảnh: đo lại kích thước mỗi lần để panel không bị cắt hay tràn màn hình.
    func update(text: String) {
        guard model.state == .listening else { return }
        let wasCompact = model.isCompactCapsule
        if wasCompact, !text.isEmpty {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                model.updateText(text)
            }
        } else {
            model.updateText(text)
        }
        refreshLayout()
        if wasCompact == model.isCompactCapsule {
            // SwiftUI áp layout ở nhịp runloop kế tiếp nên đo lại thêm một lần khi không đang morph.
            Task { [weak self] in
                await Task.yield()
                self?.refreshLayout()
            }
        }
    }

    func showProcessing() {
        model.show(state: .processing, title: L10n.string("dictation.overlay.processingPlaceholder"), text: model.text, tint: .orange)
        present()
    }

    /// Kết quả ở lại tới lần dictation sau (hoặc tới khi user bấm Đóng/click ra ngoài) để kịp đọc và copy.
    /// `latencyMilliseconds` là thời gian từ lúc thả phím tới khi chèn xong; `nil` thì không hiện.
    func showResult(
        _ text: String,
        engine: String,
        pasted: Bool,
        latencyMilliseconds: Int? = nil,
        needsAccessibility: Bool = false
    ) {
        let title = if pasted {
            L10n.format("dictation.overlay.resultPastedFormat", engine)
        } else if needsAccessibility {
            L10n.string("dictation.overlay.resultCopiedNeedsAccessibility")
        } else {
            L10n.string("dictation.overlay.resultCopiedNotPasted")
        }
        // Buffer user đã sửa không bị text đã polish/của engine ghi đè khi hiện kết quả.
        model.show(
            state: .result,
            title: title,
            text: model.isEdited ? model.text : text,
            tint: .green,
            caption: latencyMilliseconds.map(Self.latencyCaption) ?? ""
        )
        present()
    }

    func showTruncatedNotice() {
        model.markTruncatedNotice()
        if panel.isVisible {
            refreshLayout()
        }
    }

    /// Lỗi ở lại tới khi user đóng hoặc dictation tiếp theo: lỗi phải đọc được, không tự biến mất.
    func showError(_ message: String) {
        model.show(state: .error, title: L10n.string("dictation.overlay.errorTitle"), text: message, tint: .red)
        present()
    }

    func hide() {
        model.hide()
        panel.allowsKeyFocus = false
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
    }

    /// Dán ⌘V: hạ cờ key focus, xoá firstResponder, ẩn panel và trả activation cho app đích
    /// (không gọi `resignKey()` trực tiếp vì trong AppKit đó chỉ là override hook).
    func suspendForPaste() {
        DebugLog.write("[dictation] suspend panel for paste")
        let hadKeyWindow = panel.isKeyWindow || NSApp.keyWindow != nil
        panel.allowsKeyFocus = false
        panel.makeFirstResponder(nil)
        panel.orderOut(nil)
        if hadKeyWindow,
           let target = NSWorkspace.shared.frontmostApplication,
           target.processIdentifier != ProcessInfo.processInfo.processIdentifier
        {
            target.activate()
        }
    }

    /// Khôi phục panel sau khi dán ⌘V xong để nghe tiếp mà không cướp lại key focus.
    func resumeAfterPaste() {
        panel.allowsKeyFocus = false
        panel.orderFrontRegardless()
        DebugLog.write("[dictation] tick: panel restored after paste")
    }

    /// Độ trễ hiển thị dạng "0.8s" cho dễ đọc hơn số mili-giây.
    static func latencyCaption(milliseconds: Int) -> String {
        String(format: "%.1fs", Double(max(0, milliseconds)) / 1000)
    }
}

// MARK: - Hiển thị

extension OverlayController {
    /// Text view báo chiều cao nội dung: panel cao theo chữ (kẹp [initial, 340],
    /// cho co lại khi chữ ngắn), giữ nguyên góc trên-trái của panel đang hiện.
    private func handleTranscriptHeightChange(_ textHeight: CGFloat) {
        // Capsule rỗng 48pt không dùng chiều cao text view; đợi có chữ mới mở rộng.
        if model.isCompactCapsule { return }
        let maxTextHeight = max(Self.initialTextAreaHeight, Self.maximumPanelHeight - chromeHeight)
        let cappedTextHeight = min(max(textHeight, Self.initialTextAreaHeight), maxTextHeight)
        if abs(model.transcriptHeight - cappedTextHeight) > 0.5 {
            model.transcriptHeight = cappedTextHeight
        }
        // Ở trạng thái kết quả, chiều cao do `refreshLayout()` đo theo `fittingSize`
        // (bao gồm dòng caption độ trễ, thông báo cắt 5 phút và hàng nút Copy/Paste/Close).
        if model.state == .result {
            if panel.isVisible { refreshLayout() }
            return
        }
        let desired = min(max(cappedTextHeight + chromeHeight, initialPanelHeight), Self.maximumPanelHeight)
        guard abs(model.panelHeight - desired) > 0.5 else { return }
        model.panelHeight = desired
        guard panel.isVisible else { return }
        let frame = PanelFrameClamping.clampedFrameForPanel(
            current: panel.frame,
            proposedSize: NSSize(width: panel.frame.width, height: desired),
            screen: panel.screen
        )
        applyPanelFrame(frame, animated: true)
    }

    /// Kéo panel bằng chuột qua monitor cục bộ: mouseDown trên nền hoặc trên control bắt đầu theo dõi
    /// kéo (chỉ click vào ô sửa chữ mới không kéo), di chuyển quá 4pt thì dời panel theo chuột và
    /// nuốt mouseUp để control dưới chuột không vô tình kích hoạt; thả chuột khi đã kéo thì nhớ vị trí.
    /// Trả `true` nghĩa là event bị nuốt, chỉ xảy ra ở mouseUp sau một cú kéo thật.
    private func handlePanelMouse(_ event: NSEvent) -> Bool {
        guard panel.isVisible, event.window === panel else { return false }
        switch event.type {
        case .leftMouseDown:
            guard let contentView = panel.contentView else { return false }
            let point = contentView.convert(event.locationInWindow, from: nil)
            guard let hit = contentView.hitTest(point) else { return false }
            var view: NSView? = hit
            var hitControl = false
            while let current = view {
                if current is NSTextView {
                    // Chỉ bật key focus khi user chủ động click vào ô sửa chữ.
                    panel.allowsKeyFocus = true
                    return false
                }
                if current is NSControl {
                    hitControl = true
                    break
                }
                view = current.superview
            }
            // Kéo panel không được cướp key focus khỏi app đích; trúng control thì giữ nguyên
            // first responder như trước, chỉ theo dõi để dời panel khi kéo thật.
            panel.allowsKeyFocus = false
            if !hitControl {
                panel.makeFirstResponder(nil)
            }
            dragStartMouse = NSEvent.mouseLocation
            dragStartOrigin = panel.frame.origin
            dragMoved = false
            return false
        case .leftMouseDragged:
            guard let dragStartMouse, let dragStartOrigin else { return false }
            let mouse = NSEvent.mouseLocation
            let delta = NSPoint(x: mouse.x - dragStartMouse.x, y: mouse.y - dragStartMouse.y)
            if max(abs(delta.x), abs(delta.y)) >= 4 { dragMoved = true }
            guard dragMoved else { return false }
            let proposed = NSPoint(x: dragStartOrigin.x + delta.x, y: dragStartOrigin.y + delta.y)
            let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? panel.screen
            let visible = PanelFrameClamping.visibleFrame(for: screen)
            let clamped = NSPoint(
                x: min(max(proposed.x, visible.minX - panel.frame.width + 80), visible.maxX - 80),
                y: min(max(proposed.y, visible.minY - panel.frame.height + 40), visible.maxY - 40)
            )
            // Lưu ngay vị trí kéo để `refreshLayout()` (khi partial chữ đầu về giữa lúc kéo)
            // không bao giờ kéo panel ngược về đáy giữa; huỷ animation cũ bằng duration = 0.
            lastDraggedOrigin = clamped
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                panel.animator().setFrameOrigin(clamped)
            }
        case .leftMouseUp:
            let wasDragged = dragMoved
            if wasDragged {
                let origin = panel.frame.origin
                lastDraggedOrigin = origin
                UserDefaults.standard.set(origin.x, forKey: OriginKey.x)
                UserDefaults.standard.set(origin.y, forKey: OriginKey.y)
                DebugLog.write("[dictation] hud dragged origin=\(origin.x),\(origin.y) (saved)")
            }
            dragStartMouse = nil
            dragStartOrigin = nil
            dragMoved = false
            // Đã kéo panel thật thì nuốt mouseUp: chuột đang nằm trên control ở vị trí mới,
            // để event đi tiếp sẽ kích hoạt control đó ngoài ý muốn.
            return wasDragged
        default:
            break
        }
        return false
    }

    private func present() {
        refreshLayout()
        applyMousePolicy(for: model.state)
        panel.orderFrontRegardless()
    }

    /// Đang nghe/kết quả/lỗi nhận chuột; đang xử lý panel xuyên qua để không cản gõ.
    /// Click-ra-ngoài chỉ đóng ở kết quả/lỗi: đang nghe user click ra app khác không được ẩn HUD.
    private func applyMousePolicy(for state: OverlayState) {
        panel.ignoresMouseEvents = !state.acceptsMouse
        panel.enableOutsideClickDismiss = state == .result || state == .error
    }

    /// Đo lại nội dung theo trạng thái (capsule gọn khi nghe rỗng/processing, thẻ mở rộng khi có chữ/kết quả/lỗi).
    /// Bỏ `setContentSize` đồng bộ trước `setFrame` và animate khung cửa sổ bằng `NSAnimationContext`
    /// để chuyển đổi capsule ↔ thẻ mượt, không bị nháy 1 frame.
    private func refreshLayout() {
        let visible = targetVisibleFrame()
        let width: CGFloat = if model.isCompactCapsule {
            min(DictationMetrics.overlayCompactWidth, visible.width)
        } else if model.state == .processing {
            min(DictationMetrics.overlayProcessingWidth, visible.width)
        } else {
            min(AppzPanelMetrics.overlayWidth, visible.width)
        }
        if abs(model.width - width) > 0.5 {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                model.width = width
            }
        }
        hostingView.layoutSubtreeIfNeeded()
        var fitting = hostingView.fittingSize
        let maxAllowedHeight = min(Self.maximumPanelHeight, maximumHeight(in: visible))
        let clampedHeight: CGFloat
        switch model.state {
        case .listening where model.isCompactCapsule:
            clampedHeight = DictationMetrics.overlayCompactHeight
        case .listening:
            clampedHeight = min(max(model.panelHeight, AppzPanelMetrics.overlayMinimumHeight), maxAllowedHeight)
        case .processing:
            clampedHeight = DictationMetrics.overlayCompactHeight
        case .result:
            // Kết quả có thêm caption độ trễ, notice và hàng nút Copy/Paste/Close nên đo theo
            // `fittingSize`; nếu quá trần thì thu gọn `transcriptHeight` để nút đáy không bao giờ bị lẹm.
            if fitting.height > maxAllowedHeight {
                let overflow = fitting.height - maxAllowedHeight
                let shrunk = max(Self.initialTextAreaHeight, model.transcriptHeight - overflow)
                if abs(model.transcriptHeight - shrunk) > 0.5 {
                    model.transcriptHeight = shrunk
                    hostingView.layoutSubtreeIfNeeded()
                    fitting = hostingView.fittingSize
                }
            }
            clampedHeight = min(max(fitting.height, DictationMetrics.overlayCompactHeight), maxAllowedHeight)
            model.panelHeight = clampedHeight
        case .error, .hidden:
            clampedHeight = min(max(fitting.height, DictationMetrics.overlayCompactHeight), maxAllowedHeight)
            model.panelHeight = clampedHeight
        }
        let size = NSSize(width: width, height: clampedHeight)
        let targetFrame: NSRect
        if panel.isVisible {
            if lastDraggedOrigin == nil {
                let anchor = NSPoint(
                    x: visible.midX,
                    y: visible.minY + AppzPanelMetrics.overlayBottomInset + size.height / 2
                )
                targetFrame = PanelFrameClamping.clampedFrame(size: size, near: anchor)
            } else {
                targetFrame = PanelFrameClamping.clampedFrameForPanel(current: panel.frame, proposedSize: size, screen: panel.screen)
            }
        } else if let lastDraggedOrigin {
            // Hiện lại đúng chỗ user kéo lần cuối trong phiên này, vẫn kẹp trong `visibleFrame`.
            let candidate = NSRect(origin: lastDraggedOrigin, size: size)
            targetFrame = PanelFrameClamping.clampedFrameForPanel(current: candidate, proposedSize: size, screen: targetScreen())
        } else {
            let anchor = NSPoint(
                x: visible.midX,
                y: visible.minY + AppzPanelMetrics.overlayBottomInset + size.height / 2
            )
            targetFrame = PanelFrameClamping.clampedFrame(size: size, near: anchor)
        }
        applyPanelFrame(targetFrame, animated: panel.isVisible)
    }

    private func applyPanelFrame(_ targetFrame: NSRect, animated: Bool) {
        guard panel.frame != targetFrame else { return }
        if animated, !dragMoved {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
    }

    /// Chiều cao tối đa còn dùng được trong `visibleFrame` của màn hình đích.
    private func maximumHeight(in visible: NSRect) -> CGFloat {
        max(
            AppzPanelMetrics.overlayMinimumHeight,
            visible.height - AppzPanelMetrics.overlayBottomInset - AppzPanelMetrics.overlayTopInset
        )
    }
}
