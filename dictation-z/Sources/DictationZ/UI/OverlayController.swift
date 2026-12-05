import AppKit
import AppzUI
import SwiftUI

@MainActor
final class OverlayModel: ObservableObject {
    @Published var title = ""
    @Published var text = ""
    @Published var tint: Color = .secondary
    /// Ghi chú nhỏ dưới nội dung (độ trễ xử lý); rỗng là không hiện.
    @Published var caption = ""

    func update(title: String, text: String, tint: Color, caption: String = "") {
        self.title = title
        self.text = text
        self.tint = tint
        self.caption = caption
    }
}

struct OverlayView: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(model.tint)
                .frame(width: 9, height: 9)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(model.text.isEmpty ? "Đang nghe…" : model.text)
                    .font(.system(size: 15))
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !model.caption.isEmpty {
                    Text(model.caption)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: 560, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.08)))
    }
}

/// Panel nổi dưới đáy màn hình, không cướp focus, click xuyên qua.
@MainActor
final class OverlayController {
    private static let panelWidth: CGFloat = 560
    private static let minimumHeight: CGFloat = 96
    /// Khoảng hở dưới đáy và trên đỉnh màn hình, dùng cho cả vị trí lẫn giới hạn chiều cao.
    private static let bottomInset: CGFloat = 80
    private static let topInset: CGFloat = 24

    private let model = OverlayModel()
    private let panel: AppzFloatingPanel
    private let hostingView: NSHostingView<OverlayView>
    private var hideTask: Task<Void, Never>?
    /// Token observer đổi thông số màn hình; `nonisolated(unsafe)` để `deinit` (nonisolated) gỡ được.
    private nonisolated(unsafe) var screenObserver: NSObjectProtocol?

    init() {
        let hostingView = NSHostingView(rootView: OverlayView(model: model))
        self.hostingView = hostingView
        panel = AppzFloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.panelWidth, height: Self.minimumHeight),
            enableOutsideClickDismiss: false
        )
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
        panel.contentView = hostingView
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
        hideTask?.cancel()
        model.update(title: engine ?? "Đang nghe", text: "", tint: .red)
        present()
    }

    /// Text stream về theo từng mảnh: đo lại kích thước mỗi lần để panel không bị cắt hay tràn màn hình.
    func update(text: String) {
        model.text = text
        refreshLayout()
        // SwiftUI áp layout ở nhịp runloop kế tiếp nên đo lại thêm một lần sau khi nó cập nhật xong.
        Task { [weak self] in
            await Task.yield()
            self?.refreshLayout()
        }
    }

    func showProcessing() {
        model.update(title: "Đang xử lý…", text: model.text, tint: .orange)
        present()
    }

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
        model.update(
            title: title,
            text: text,
            tint: .green,
            caption: latencyMilliseconds.map(Self.latencyCaption) ?? ""
        )
        present()
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(pasted ? 700 : 2500))
            self?.hide()
        }
    }

    func showError(_ message: String) {
        model.update(title: "Lỗi", text: message, tint: .yellow)
        present()
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2200))
            self?.hide()
        }
    }

    func hide() {
        hideTask?.cancel()
        hideTask = nil
        panel.orderOut(nil)
    }

    private func present() {
        refreshLayout()
        panel.orderFrontRegardless()
    }

    /// Độ trễ hiển thị dạng "0.8s" cho dễ đọc hơn số mili-giây.
    static func latencyCaption(milliseconds: Int) -> String {
        String(format: "%.1fs", Double(max(0, milliseconds)) / 1000)
    }

    /// Đo lại nội dung theo `fittingSize`, áp chiều cao đã giới hạn rồi căn lại vị trí.
    private func refreshLayout() {
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let height = min(max(Self.minimumHeight, fitting.height), maximumHeight())
        panel.setContentSize(NSSize(width: Self.panelWidth, height: height))
        position()
    }

    /// Chiều cao tối đa còn dùng được trong `visibleFrame` của màn hình đích.
    private func maximumHeight() -> CGFloat {
        guard let visible = targetScreen()?.visibleFrame else { return Self.minimumHeight }
        let available = visible.height - Self.bottomInset - Self.topInset
        return max(Self.minimumHeight, available)
    }

    /// Panel bám màn hình của cửa sổ đang là key (Settings), không phải màn hình dưới con trỏ chuột.
    private func targetScreen() -> NSScreen? {
        NSApp.keyWindow?.screen ?? NSScreen.main
    }

    private func position() {
        guard let visible = targetScreen()?.visibleFrame else { return }
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.minY + Self.bottomInset))
    }
}
