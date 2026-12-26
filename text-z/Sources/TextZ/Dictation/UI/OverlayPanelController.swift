import AppKit
import AppzUI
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
    /// Góc trái-dưới sau lần kéo gần nhất: panel hiện lại đúng chỗ đó trong cùng phiên app.
    private var lastDraggedOrigin: NSPoint?

    init() {
        // Đo chiều cao tự nhiên lúc đang nghe bằng view không buộc `panelHeight`,
        // rồi suy ra chrome để từ chiều cao chữ suy ngược ra chiều cao panel.
        model.show(state: .listening, title: L10n.string("dictation.overlay.accessibility.listening"), text: "", tint: .red)
        let probeView = NSHostingView(rootView: OverlayView(model: model, bindsPanelHeight: false))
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
        // Monitor thụ động: chỉ quan sát để kéo panel, không bao giờ nuốt event (click control giữ nguyên).
        if let dragMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            guard Thread.isMainThread else { return event }
            MainActor.assumeIsolated { [weak self] in self?.handlePanelMouse(event) }
            return event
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
        model.updateText(text)
        refreshLayout()
        // SwiftUI áp layout ở nhịp runloop kế tiếp nên đo lại thêm một lần sau khi nó cập nhật xong.
        Task { [weak self] in
            await Task.yield()
            self?.refreshLayout()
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
    }

    /// Lỗi ở lại tới khi user đóng hoặc dictation tiếp theo: lỗi phải đọc được, không tự biến mất.
    func showError(_ message: String) {
        model.show(state: .error, title: L10n.string("dictation.overlay.errorTitle"), text: message, tint: .red)
        present()
    }

    func hide() {
        model.hide()
        panel.makeFirstResponder(nil)
        if panel.isKeyWindow { panel.resignKey() }
        panel.orderOut(nil)
    }

    /// Dán ⌘V: panel có thể đang giữ key window (sau khi user kéo/click nút/sửa chữ trên HUD)
    /// nên phải xoá firstResponder, resign key + orderOut và trả activation cho app đích.
    func suspendForPaste() {
        DebugLog.write("[dictation] suspend panel for paste")
        let hadKeyWindow = panel.isKeyWindow || NSApp.keyWindow != nil
        panel.makeFirstResponder(nil)
        if panel.isKeyWindow { panel.resignKey() }
        panel.orderOut(nil)
        if hadKeyWindow,
           let target = NSWorkspace.shared.frontmostApplication,
           target.processIdentifier != ProcessInfo.processInfo.processIdentifier
        {
            target.activate()
        }
    }

    /// Khôi phục panel sau khi dán ⌘V xong để nghe tiếp / paused resume như thường.
    func resumeAfterPaste() {
        panel.orderFrontRegardless()
        panel.makeKey()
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
        if frame != panel.frame {
            panel.setFrame(frame, display: true)
        }
    }

    /// Kéo panel bằng chuột qua monitor thụ động: mouseDown trên nền (không trúng text/control) bắt đầu kéo,
    /// di chuyển quá 4pt thì dời panel theo chuột, thả chuột thì nhớ vị trí cho lần hiện sau.
    private func handlePanelMouse(_ event: NSEvent) {
        guard panel.isVisible, event.window === panel else { return }
        switch event.type {
        case .leftMouseDown:
            guard let contentView = panel.contentView else { return }
            let point = contentView.convert(event.locationInWindow, from: nil)
            guard let hit = contentView.hitTest(point) else { return }
            var view: NSView? = hit
            while let current = view {
                if current is NSTextView || current is NSControl { return }
                view = current.superview
            }
            dragStartMouse = NSEvent.mouseLocation
            dragStartOrigin = panel.frame.origin
            dragMoved = false
        case .leftMouseDragged:
            guard let dragStartMouse, let dragStartOrigin else { return }
            let mouse = NSEvent.mouseLocation
            let delta = NSPoint(x: mouse.x - dragStartMouse.x, y: mouse.y - dragStartMouse.y)
            if max(abs(delta.x), abs(delta.y)) >= 4 { dragMoved = true }
            guard dragMoved else { return }
            let proposed = NSPoint(x: dragStartOrigin.x + delta.x, y: dragStartOrigin.y + delta.y)
            let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? panel.screen
            let visible = PanelFrameClamping.visibleFrame(for: screen)
            let clamped = NSPoint(
                x: min(max(proposed.x, visible.minX - panel.frame.width + 80), visible.maxX - 80),
                y: min(max(proposed.y, visible.minY - panel.frame.height + 40), visible.maxY - 40)
            )
            panel.setFrameOrigin(clamped)
        case .leftMouseUp:
            if dragMoved {
                lastDraggedOrigin = panel.frame.origin
                DebugLog.write("[dictation] hud dragged origin=\(panel.frame.origin.x),\(panel.frame.origin.y)")
            }
            dragStartMouse = nil
            dragStartOrigin = nil
            dragMoved = false
        default:
            break
        }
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

    /// Đo lại nội dung theo `fittingSize`, kẹp chiều rộng/cao vào `visibleFrame` rồi căn lại vị trí.
    /// Panel đang hiện giữ góc trên-trái (kể cả vị trí user vừa kéo); panel chưa hiện mới căn đáy giữa.
    private func refreshLayout() {
        let visible = targetVisibleFrame()
        let width = min(AppzPanelMetrics.overlayWidth, visible.width)
        if abs(model.width - width) > 0.5 {
            model.width = width
            // SwiftUI chỉ áp chiều rộng mới ở nhịp runloop kế tiếp: đo lại sau đó cho khớp.
            Task { [weak self] in
                await Task.yield()
                self?.refreshLayout()
            }
        }
        hostingView.layoutSubtreeIfNeeded()
        var fitting = hostingView.fittingSize
        let maxAllowedHeight = min(Self.maximumPanelHeight, maximumHeight(in: visible))
        let height: CGFloat
        switch model.state {
        case .listening:
            // Chiều cao do `panelHeight` (theo chiều cao chữ) quyết định; fitting chỉ để tham chiếu.
            height = model.panelHeight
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
            height = fitting.height
            model.panelHeight = min(max(fitting.height, AppzPanelMetrics.overlayMinimumHeight), maxAllowedHeight)
        case .processing, .error, .hidden:
            // Không có ô chữ: cao theo nội dung tự nhiên, đồng bộ ngược vào `panelHeight`
            // để lần hiện ô chữ kế tiếp bắt đầu từ chiều cao vừa rồi.
            height = fitting.height
            model.panelHeight = min(max(fitting.height, AppzPanelMetrics.overlayMinimumHeight), Self.maximumPanelHeight)
        }
        let clampedHeight = min(max(height, AppzPanelMetrics.overlayMinimumHeight), maxAllowedHeight)
        let size = NSSize(width: width, height: clampedHeight)
        panel.setContentSize(size)
        if panel.isVisible {
            let frame = PanelFrameClamping.clampedFrameForPanel(current: panel.frame, proposedSize: size, screen: panel.screen)
            if frame != panel.frame {
                panel.setFrame(frame, display: true)
            }
        } else if let lastDraggedOrigin {
            // Hiện lại đúng chỗ user kéo lần cuối trong phiên này, vẫn kẹp trong `visibleFrame`.
            let candidate = NSRect(origin: lastDraggedOrigin, size: size)
            let frame = PanelFrameClamping.clampedFrameForPanel(current: candidate, proposedSize: size, screen: targetScreen())
            if frame != panel.frame {
                panel.setFrame(frame, display: true)
            }
        } else {
            position(in: visible, size: size)
        }
    }

    /// Chiều cao tối đa còn dùng được trong `visibleFrame` của màn hình đích.
    private func maximumHeight(in visible: NSRect) -> CGFloat {
        max(
            AppzPanelMetrics.overlayMinimumHeight,
            visible.height - AppzPanelMetrics.overlayBottomInset - AppzPanelMetrics.overlayTopInset
        )
    }

    /// Căn giữa theo chiều ngang, neo trên `bottomInset` rồi kẹp vào `visibleFrame` bằng clamping chung AppzUI.
    private func position(in visible: NSRect, size: NSSize) {
        let anchor = NSPoint(
            x: visible.midX,
            y: visible.minY + AppzPanelMetrics.overlayBottomInset + size.height / 2
        )
        let frame = PanelFrameClamping.clampedFrame(size: size, near: anchor)
        if panel.frame != frame {
            panel.setFrame(frame, display: true)
        }
    }
}

// MARK: - Màn hình đích

/// Overlay phải hiện ở màn hình nơi user đang gõ, không phải màn hình của cửa sổ Settings (key window của app).
extension OverlayController {
    /// `visibleFrame` của màn hình đích, đã kẹp theo màn hình con trỏ khi không đọc được cửa sổ app khác.
    func targetVisibleFrame() -> NSRect {
        PanelFrameClamping.visibleFrame(for: targetScreen())
    }

    func targetScreen() -> NSScreen? {
        Self.focusedWindowScreen() ?? Self.screenUnderMouse()
    }

    static func screenUnderMouse() -> NSScreen? {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(location, $0.frame, false) }
    }

    /// Màn hình của cửa sổ đang focus ở app frontmost.
    /// `nil` khi app frontmost là chính Dictation (Settings đang mở) hoặc không đọc được danh sách cửa sổ.
    static func focusedWindowScreen() -> NSScreen? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let bounds = largestWindowBounds(pid: app.processIdentifier)
        else { return nil }
        return screen(overlappingCoreGraphics: bounds)
    }

    /// Cửa sổ lớp thường lớn nhất của app. Chỉ đọc hình học: không cần quyền Screen Recording.
    static func largestWindowBounds(pid: pid_t) -> CGRect? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        var best: CGRect?
        for window in windows {
            guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let dictionary = window[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary),
                  bounds.width > 1, bounds.height > 1
            else { continue }
            if bounds.width * bounds.height > (best.map { $0.width * $0.height } ?? 0) {
                best = bounds
            }
        }
        return best
    }

    /// Chọn màn hình chồng lấn nhiều nhất. `bounds` ở toạ độ CG (gốc trên-trái màn hình chính) nên phải đổi
    /// `NSScreen.frame` sang cùng hệ toạ độ trước khi so.
    static func screen(overlappingCoreGraphics bounds: CGRect) -> NSScreen? {
        guard let top = mainDisplayTop() else { return nil }
        var best: (screen: NSScreen, area: CGFloat)?
        for screen in NSScreen.screens {
            let frame = screen.frame
            let cgFrame = CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
            let overlap = cgFrame.intersection(bounds)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > (best?.area ?? 0) {
                best = (screen, area)
            }
        }
        return best?.screen
    }

    /// Mép trên của màn hình chính trong toạ độ NS (màn hình có gốc 0,0).
    static func mainDisplayTop() -> CGFloat? {
        NSScreen.screens.first { $0.frame.origin == .zero }?.frame.maxY ?? NSScreen.main?.frame.maxY
    }
}
