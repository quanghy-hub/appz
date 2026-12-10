import AppKit
import AppzUI
import CoreGraphics
import SwiftUI

/// Trạng thái của panel overlay.
///
/// Trước đây overlay không có state nên luôn hiện "Đang nghe…" kể cả khi đang xử lý, và luôn xuyên chuột.
/// `state` quyết định chữ mờ, màu, và việc panel có nhận chuột hay không.
enum OverlayState: Equatable {
    case hidden
    case listening
    case processing
    case result
    case error

    /// Chữ mờ khi chưa có nội dung — nói đúng việc đang xảy ra thay vì luôn "Đang nghe…".
    var placeholder: String {
        switch self {
        case .listening: "Đang nghe…"
        case .processing: "Đang xử lý…"
        case .hidden, .result, .error: ""
        }
    }

    /// Chỉ kết quả và lỗi nhận chuột (để copy/đóng); lúc đang nghe panel phải xuyên qua cho user gõ.
    var acceptsMouse: Bool {
        self == .result || self == .error
    }

    /// Trạng thái đọc cho VoiceOver.
    var accessibilityDescription: String {
        switch self {
        case .hidden: "Ẩn"
        case .listening: "Đang nghe"
        case .processing: "Đang xử lý"
        case .result: "Kết quả dictation"
        case .error: "Lỗi dictation"
        }
    }
}

@MainActor
final class OverlayModel: ObservableObject {
    @Published private(set) var state: OverlayState = .hidden
    @Published var title = ""
    @Published var text = ""
    @Published var tint: Color = .secondary
    /// Ghi chú nhỏ dưới nội dung (độ trễ xử lý); rỗng là không hiện.
    @Published var caption = ""
    /// Chiều rộng do controller kẹp theo `visibleFrame`; view không tự khai lại số đo.
    @Published var width = AppzPanelMetrics.overlayWidth
    /// Đã copy nội dung bằng nút trong panel.
    @Published private(set) var copied = false
    /// Controller gắn để nút Đóng gọi `hide()`.
    var onDismiss: (() -> Void)?

    func show(state: OverlayState, title: String, text: String, tint: Color, caption: String = "") {
        self.state = state
        self.title = title
        self.text = text
        self.tint = tint
        self.caption = caption
        copied = false
    }

    /// Chỉ nhận text mới khi còn đang nghe: kết quả/lỗi đã chốt thì không bị partial cũ vẽ đè.
    func updateText(_ newText: String) {
        guard state == .listening else { return }
        text = newText
    }

    func hide() {
        state = .hidden
        text = ""
        caption = ""
        copied = false
    }

    /// Copy nội dung đang hiện rồi đổi nhãn nút thành "Đã copy".
    func copyToPasteboard() {
        guard !text.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        copied = true
    }
}

struct OverlayView: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        HStack(alignment: .top, spacing: AppzSettingsMetrics.rowSpacing + 2) {
            Circle()
                .fill(model.tint)
                .frame(width: DictationMetrics.overlayDotSize, height: DictationMetrics.overlayDotSize)
                .padding(.top, DictationMetrics.overlayDotTopPadding)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing / 2) {
                Text(model.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                content
                if !model.caption.isEmpty {
                    Text(model.caption)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
                if model.state.acceptsMouse {
                    actions
                }
            }
        }
        .padding(.horizontal, AppzSettingsMetrics.detailPadding - 6)
        .padding(.vertical, AppzSettingsMetrics.rowSpacing + 4)
        .frame(width: model.width, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: DictationMetrics.overlayCornerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DictationMetrics.overlayCornerRadius, style: .continuous).strokeBorder(.white.opacity(0.08)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.state.accessibilityDescription)
    }

    @ViewBuilder
    private var content: some View {
        if model.text.isEmpty {
            Text(model.state.placeholder)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(model.text)
                .font(.system(size: 15))
                .lineLimit(6)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var actions: some View {
        HStack(spacing: AppzSettingsMetrics.rowSpacing) {
            if !model.text.isEmpty {
                Button(model.copied ? "Đã copy" : "Copy") { model.copyToPasteboard() }
                    .controlSize(.small)
                    .accessibilityLabel("Copy nội dung ra clipboard")
            }
            Button("Đóng") { model.onDismiss?() }
                .controlSize(.small)
                .accessibilityLabel("Đóng overlay")
            Spacer()
        }
        .padding(.top, AppzSettingsMetrics.rowSpacing / 4)
    }
}

/// Panel nổi dưới đáy màn hình, không cướp focus. Chỉ nhận chuột khi hiện kết quả hoặc lỗi.
@MainActor
final class OverlayController {
    private let model = OverlayModel()
    private let panel: AppzFloatingPanel
    private let hostingView: NSHostingView<OverlayView>
    /// Token observer đổi thông số màn hình; `nonisolated(unsafe)` để `deinit` (nonisolated) gỡ được.
    private nonisolated(unsafe) var screenObserver: NSObjectProtocol?

    init() {
        let hostingView = NSHostingView(rootView: OverlayView(model: model))
        self.hostingView = hostingView
        panel = AppzFloatingPanel(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: AppzPanelMetrics.overlayWidth,
                height: AppzPanelMetrics.overlayMinimumHeight
            ),
            enableOutsideClickDismiss: false
        )
        panel.hasShadow = true
        panel.contentView = hostingView
        panel.onDismiss = { [weak self] in self?.hide() }
        model.onDismiss = { [weak self] in self?.hide() }
        applyMousePolicy(for: model.state)
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshLayout() }
        }
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    func showListening(engine: String?) {
        model.show(state: .listening, title: engine ?? "Đang nghe", text: "", tint: .red)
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
        model.show(state: .processing, title: "Đang xử lý…", text: model.text, tint: .orange)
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
            "Đã chèn · \(engine)"
        } else if needsAccessibility {
            "Đã copy (cần quyền Accessibility)"
        } else {
            "Đã copy (không tự dán được)"
        }
        model.show(
            state: .result,
            title: title,
            text: text,
            tint: .green,
            caption: latencyMilliseconds.map(Self.latencyCaption) ?? ""
        )
        present()
    }

    /// Lỗi ở lại tới khi user đóng hoặc dictation tiếp theo: lỗi phải đọc được, không tự biến mất.
    func showError(_ message: String) {
        model.show(state: .error, title: "Lỗi", text: message, tint: .red)
        present()
    }

    func hide() {
        model.hide()
        panel.orderOut(nil)
    }

    /// Độ trễ hiển thị dạng "0.8s" cho dễ đọc hơn số mili-giây.
    static func latencyCaption(milliseconds: Int) -> String {
        String(format: "%.1fs", Double(max(0, milliseconds)) / 1000)
    }

    // MARK: - Hiển thị

    private func present() {
        refreshLayout()
        applyMousePolicy(for: model.state)
        panel.orderFrontRegardless()
    }

    /// Chỉ kết quả/lỗi nhận chuột; lúc đang nghe/đang xử lý panel phải xuyên qua để không cản gõ.
    private func applyMousePolicy(for state: OverlayState) {
        panel.ignoresMouseEvents = !state.acceptsMouse
        panel.enableOutsideClickDismiss = state.acceptsMouse
    }

    /// Đo lại nội dung theo `fittingSize`, kẹp chiều rộng/cao vào `visibleFrame` rồi căn lại vị trí.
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
        let fitting = hostingView.fittingSize
        let height = min(max(AppzPanelMetrics.overlayMinimumHeight, fitting.height), maximumHeight(in: visible))
        let size = NSSize(width: width, height: height)
        panel.setContentSize(size)
        position(in: visible, size: size)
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
    /// `nil` khi app frontmost là chính Dictation-Z (Settings đang mở) hoặc không đọc được danh sách cửa sổ.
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
