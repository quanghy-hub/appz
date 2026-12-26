import AppKit
import AppzUI
import SwiftUI

struct OverlayView: View {
    @ObservedObject var model: OverlayModel
    /// Chỉ root chính mới buộc chiều cao theo `panelHeight`; view đo ở controller (probe)
    /// tắt đi để lấy chiều cao tự nhiên khi đang nghe làm mốc chrome.
    var bindsPanelHeight = true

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
                // Hàng điều khiển chỉ ở đang nghe: waveform thật theo mức micro + pause/commit/cancel + đồng hồ.
                if model.state == .listening {
                    listeningControls
                }
                if !model.caption.isEmpty {
                    Text(model.caption)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
                if model.state == .result, model.isTruncatedNotice {
                    Text(L10n.string("dictation.overlay.audioTruncatedNotice"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .accessibilityLabel(L10n.string("dictation.overlay.audioTruncatedNotice"))
                }
                // Nút copy/đóng chỉ ở kết quả/lỗi; đang nghe chỉ có ô sửa chữ để panel không phình chiều cao.
                if model.state == .result || model.state == .error {
                    actions
                }
            }
        }
        .padding(.horizontal, AppzSettingsMetrics.detailPadding - 6)
        .padding(.vertical, AppzSettingsMetrics.rowSpacing + 4)
        .frame(
            width: model.width,
            height: bindsPanelHeight && model.state == .listening ? model.panelHeight : nil,
            alignment: .topLeading
        )
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: DictationMetrics.overlayCornerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DictationMetrics.overlayCornerRadius, style: .continuous).strokeBorder(.white.opacity(0.08)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.state.accessibilityDescription)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .listening, .result:
            // Đang nghe và kết quả: ô nhập một dòng để user sửa chữ nhận sai ngay;
            // partials mới chỉ nối thêm vào cuối buffer đã sửa (xem OverlayModel.updateText).
            ZStack(alignment: .topLeading) {
                if model.text.isEmpty, !model.state.placeholder.isEmpty {
                    Text(model.state.placeholder)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .allowsHitTesting(false)
                }
                EditableTranscriptField(
                    text: model.text,
                    placeholder: model.state.placeholder,
                    partialRange: model.state == .listening ? model.partialRange : nil,
                    onEdit: { model.markEdited($0) },
                    onHeightChange: { model.reportTranscriptHeight($0) }
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: model.transcriptHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(L10n.string("dictation.overlay.transcriptAccessibilityLabel"))
        case .processing, .error, .hidden:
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
    }

    /// Hàng dưới ô chữ khi đang nghe: sóng âm theo mức micro thật (RMS từ controller),
    /// nút tạm dừng/chốt/huỷ và nhãn engine + đồng hồ (đóng băng khi paused).
    @ViewBuilder private var listeningControls: some View {
        if model.state == .listening, !model.isPaused {
            TimelineView(.periodic(from: .now, by: 0.1)) { context in
                listeningControlsContent(at: context.date)
            }
        } else {
            listeningControlsContent(at: Date())
        }
    }

    private func listeningControlsContent(at date: Date) -> some View {
        HStack(spacing: AppzSettingsMetrics.rowSpacing) {
            waveform(at: date)
            controlButton(
                systemName: model.isPaused ? "play.fill" : "pause.fill",
                label: model.isPaused ? L10n.string("dictation.overlay.resumeButton") : L10n.string("dictation.overlay.pauseButton")
            ) { model.onPause?() }
            controlButton(systemName: "checkmark", label: L10n.string("dictation.overlay.insertButton")) { model.onCommit?() }
            controlButton(systemName: "xmark", label: L10n.string("dictation.overlay.cancelButton")) { model.onCancel?() }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 1) {
                if !model.engineName.isEmpty {
                    Text(model.engineName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 4) {
                    Text(OverlayModel.timerLabel(model.elapsed(at: date)))
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(model.isPaused ? .tertiary : .secondary)
                    if model.isPaused {
                        Text(L10n.string("dictation.overlay.pausedLabel"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .padding(.top, AppzSettingsMetrics.rowSpacing / 4)
    }

    /// 5 vạch sóng: cao theo mức micro thật, nhấp nhô theo thời gian; paused thì phẳng và mờ.
    private func waveform(at date: Date) -> some View {
        let level = model.isPaused ? 0 : model.micLevel
        let phase = date.timeIntervalSinceReferenceDate
        return HStack(alignment: .center, spacing: 2) {
            ForEach(0 ..< 5, id: \.self) { index in
                let wave = 0.5 + 0.5 * sin(phase * 7 + Double(index) * 1.4)
                let height = 4 + CGFloat(level) * 10 * CGFloat(wave) + CGFloat(wave) * 1.5
                Capsule()
                    .fill(Color.secondary)
                    .frame(width: 3, height: max(3, height))
            }
        }
        .opacity(model.isPaused ? 0.35 : 0.8)
        .accessibilityHidden(true)
    }

    /// Nút điều khiển của hàng đang nghe: hit target 28pt (>= 24pt) và có nhãn VoiceOver.
    private func controlButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .frame(width: 28, height: 28)
        .accessibilityLabel(label)
    }

    private var actions: some View {
        HStack(spacing: AppzSettingsMetrics.rowSpacing) {
            if !model.text.isEmpty {
                Button(model.copied ? L10n.string("dictation.overlay.copiedButton") : L10n.string("dictation.overlay.copyButton")) { model.copyToPasteboard() }
                    .controlSize(.small)
                    .accessibilityLabel(L10n.string("dictation.overlay.copyAccessibilityLabel"))
            }
            if model.state == .result, !model.text.isEmpty {
                Button(L10n.string("dictation.overlay.pasteButton")) { model.onPaste?() }
                    .controlSize(.small)
                    .accessibilityLabel(L10n.string("dictation.overlay.pasteAccessibilityLabel"))
            }
            Button(L10n.string("dictation.overlay.closeButton")) { model.onDismiss?() }
                .controlSize(.small)
                .accessibilityLabel(L10n.string("dictation.overlay.closeAccessibilityLabel"))
            Spacer()
        }
        .padding(.top, AppzSettingsMetrics.rowSpacing / 4)
    }
}

/// Ô nhập một dòng cho transcript đang nghe/kết quả: user click vào sửa chữ nhận sai,
/// mọi lần gõ đều báo về model qua `onEdit` để model đánh dấu buffer đã sửa.
private struct EditableTranscriptField: NSViewRepresentable {
    var text: String
    var placeholder: String
    /// Vùng partial chưa commit (chỉ khi đang nghe) để tô `secondaryLabelColor`.
    var partialRange: Range<String.Index>?
    var onEdit: (String) -> Void
    /// Báo chiều cao nội dung đo được (đã gồm inset) để panel cao theo chữ.
    var onHeightChange: ((CGFloat) -> Void)?

    /// Chữ đã commit màu chính, phần partial ở cuối màu phụ; gõ tay của user giữ nguyên kiểu mặc định.
    static func styledText(_ text: String, partialRange: Range<String.Index>?) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 15),
            .foregroundColor: NSColor.labelColor
        ])
        if let partialRange, !text.isEmpty {
            var nsRange = NSRange(partialRange, in: text)
            nsRange.location = min(nsRange.location, text.utf16.count)
            nsRange.length = min(nsRange.length, text.utf16.count - nsRange.location)
            if nsRange.length > 0 {
                result.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: nsRange)
            }
        }
        return result
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        let textView = NSTextView()
        textView.isEditable = true
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: 15)
        textView.textColor = .labelColor
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 0, height: 0)
        textView.delegate = context.coordinator
        context.coordinator.onEdit = onEdit
        context.coordinator.onHeightChange = onHeightChange
        context.coordinator.isApplyingText = true
        textView.textStorage?.setAttributedString(Self.styledText(text, partialRange: partialRange))
        context.coordinator.isApplyingText = false
        context.coordinator.appliedText = text
        context.coordinator.appliedRange = partialRange
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        context.coordinator.onEdit = onEdit
        context.coordinator.onHeightChange = onHeightChange
        // Ghi khi chữ từ partial thay đổi, hoặc khi chỉ vùng tô thay đổi (commit/new segment
        // với cùng một chuỗi). User vừa gõ thì string đã bằng text: bỏ qua để không đá con trỏ
        // và giữ nguyên kiểu gõ, nhưng vẫn đo lại chiều cao (đổi bề rộng cũng đổi số dòng).
        let textChanged = textView.string != text
        let stylingOnlyChanged = text == context.coordinator.appliedText && partialRange != context.coordinator.appliedRange
        guard textChanged || stylingOnlyChanged else {
            context.coordinator.reportHeight(for: textView)
            return
        }
        let selected = textView.selectedRange()
        let caretAtEnd = selected.location + selected.length >= textView.string.utf16.count
        context.coordinator.isApplyingText = true
        textView.textStorage?.setAttributedString(Self.styledText(text, partialRange: partialRange))
        context.coordinator.isApplyingText = false
        context.coordinator.appliedText = text
        context.coordinator.appliedRange = partialRange
        let length = text.utf16.count
        if caretAtEnd {
            textView.setSelectedRange(NSRange(location: length, length: 0))
            textView.scrollRangeToVisible(textView.selectedRange())
        } else {
            let location = min(selected.location, length)
            textView.setSelectedRange(NSRange(location: location, length: min(selected.length, length - location)))
        }
        context.coordinator.reportHeight(for: textView)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onEdit: onEdit, onHeightChange: onHeightChange)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onEdit: (String) -> Void
        var onHeightChange: ((CGFloat) -> Void)?
        /// Mốc chữ/vùng tô đã áp lên text view để phân biệt gõ tay với thay đổi từ model.
        var appliedText: String?
        var appliedRange: Range<String.Index>?
        /// Chiều cao đã báo gần nhất; chỉ báo lại khi lệch hơn 0.5pt để tránh vòng lặp layout.
        var lastReportedHeight: CGFloat?
        /// Đang ghi chữ từ model: bỏ qua `textDidChange` để không tự đánh dấu đã sửa tay.
        var isApplyingText = false

        init(onEdit: @escaping (String) -> Void, onHeightChange: ((CGFloat) -> Void)? = nil) {
            self.onEdit = onEdit
            self.onHeightChange = onHeightChange
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView, !isApplyingText else { return }
            onEdit(textView.string)
            reportHeight(for: textView)
        }

        /// Đo chiều cao nội dung: `usedRect` của layout manager cộng inset trên+dưới,
        /// tối thiểu một dòng để ô chữ trống không xẹp.
        func reportHeight(for textView: NSTextView) {
            let height = Self.measuredHeight(textView)
            guard height > 0, abs(height - (lastReportedHeight ?? -.greatestFiniteMagnitude)) > 0.5 else { return }
            lastReportedHeight = height
            onHeightChange?(height)
        }

        static func measuredHeight(_ textView: NSTextView) -> CGFloat {
            guard textView.bounds.width > 0,
                  let layoutManager = textView.layoutManager,
                  let textContainer = textView.textContainer
            else { return 0 }
            layoutManager.ensureLayout(for: textContainer)
            let insetHeight = textView.textContainerInset.height * 2
            let usedHeight = layoutManager.usedRect(for: textContainer).height + insetHeight
            let singleLineHeight = layoutManager.defaultLineHeight(for: textView.font ?? .systemFont(ofSize: 15)) + insetHeight
            return max(usedHeight, singleLineHeight)
        }
    }
}

/// Hosting view của HUD: vùng nền không có control nhận mouseDown nên kéo được panel
/// (`isMovableByWindowBackground`); ô chữ và nút tự xử lý mouseDown nên không bị kéo.
@MainActor
final class DraggableOverlayHostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { true }
}

/// Panel nổi nhưng nhận keyboard khi user click vào ô sửa chữ (`canBecomeKey`),
/// vẫn là nonactivating panel của AppzFloatingPanel nên không cướp focus app người dùng.
@MainActor
final class KeyableFloatingPanel: AppzFloatingPanel {
    override var canBecomeKey: Bool { true }
}
