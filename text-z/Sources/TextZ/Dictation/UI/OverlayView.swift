import AppKit
import AppzUI
import SwiftUI

struct OverlayView: View {
    @ObservedObject var model: OverlayModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Chỉ root chính mới buộc chiều cao theo `panelHeight`; view đo ở controller (probe)
    /// tắt đi để lấy chiều cao tự nhiên khi đang nghe làm mốc chrome.
    var bindsPanelHeight = true

    private var usesCapsuleShape: Bool {
        model.isCompactCapsule || model.state == .processing
    }

    var body: some View {
        Group {
            if model.state == .listening {
                // Giữ cùng một cây view + thanh điều khiển khi morph từ capsule rỗng sang thẻ mở rộng
                // để sóng âm, chấm pulse và các nút không bị dựng lại hay nháy.
                listeningView
            } else if model.state == .processing {
                processingCapsule
            } else if model.state == .error {
                errorCard
            } else {
                resultCard
            }
        }
        .background(OverlayGlassBackground(isCapsule: usesCapsuleShape))
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: usesCapsuleShape)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: model.state)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.state.accessibilityDescription)
    }

    /// Giao diện nghe thống nhất: lúc chưa có chữ chỉ hiện thanh capsule gọn (`48pt`);
    /// khi chữ bắt đầu về thì trượt mở `EditableTranscriptField` ngay phía trên cùng thanh đó.
    private var listeningView: some View {
        let expanded = !model.isCompactCapsule
        return VStack(alignment: .leading, spacing: expanded ? AppzSettingsMetrics.rowSpacing : 0) {
            if expanded {
                EditableTranscriptField(
                    text: model.text,
                    partialRange: model.partialRange,
                    onEdit: { model.markEdited($0) },
                    onHeightChange: { model.reportTranscriptHeight($0) }
                )
                .frame(height: model.transcriptHeight)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(L10n.string("dictation.overlay.transcriptAccessibilityLabel"))
                .transition(.opacity.combined(with: .move(edge: .bottom)))

                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: 0.75)
                    .transition(.opacity)
            }

            // Giảm chuyển động: nhịp 1s và đóng băng pha pulse/sóng (timer vẫn chạy theo giờ thật).
            TimelineView(.periodic(from: .now, by: (model.isPaused || reduceMotion) ? 1.0 : 0.06)) { context in
                let visualDate = reduceMotion ? Date(timeIntervalSinceReferenceDate: 0) : context.date
                HStack(spacing: 8) {
                    OverlayPulseDot(color: model.tint, isAnimating: !model.isPaused && !reduceMotion, date: visualDate)
                    OverlayWaveform(level: model.micLevel, isPaused: model.isPaused || reduceMotion, date: visualDate)
                    if expanded {
                        controlButtons
                        Spacer(minLength: 8)
                    } else {
                        Spacer(minLength: 4)
                    }
                    if !model.shortEngineName.isEmpty {
                        OverlayEngineBadge(text: model.shortEngineName)
                    }
                    HStack(spacing: 4) {
                        Text(OverlayModel.timerLabel(model.elapsed(at: context.date)))
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(model.isPaused ? .tertiary : .secondary)
                            .fixedSize()
                        if expanded, model.isPaused {
                            Text(L10n.string("dictation.overlay.pausedLabel"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    if !expanded {
                        controlButtons
                    }
                }
            }
        }
        .padding(
            .horizontal,
            expanded ? DictationMetrics.overlayCardHorizontalPadding : DictationMetrics.overlayCapsuleHorizontalPadding
        )
        .padding(.vertical, expanded ? DictationMetrics.overlayCardVerticalPadding : 0)
        .frame(
            width: model.width,
            height: expanded ? (bindsPanelHeight ? model.panelHeight : nil) : DictationMetrics.overlayCompactHeight,
            alignment: expanded ? .topLeading : .center
        )
        .clipped()
    }

    /// Capsule gọn khi đang chốt/xử lý câu nói.
    private var processingCapsule: some View {
        HStack(spacing: 10) {
            OverlayProcessingDots(tint: model.tint)
            Text(model.title.isEmpty ? model.state.placeholder : model.title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.primary.opacity(0.9))
                .lineLimit(1)
        }
        .padding(.horizontal, DictationMetrics.overlayCardHorizontalPadding)
        .frame(width: model.width, height: DictationMetrics.overlayCompactHeight)
    }

    /// Thẻ kết quả (chỉ hiện khi chưa tự dán được / copy-only / bị cắt 5 phút).
    private var resultCard: some View {
        VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing * 0.75) {
            HStack(spacing: 6) {
                Image(systemName: "doc.on.clipboard.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(model.tint)
                    .accessibilityHidden(true)
                Text(model.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if !model.caption.isEmpty {
                    Text(model.caption)
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }

            EditableTranscriptField(
                text: model.text,
                partialRange: nil,
                onEdit: { model.markEdited($0) },
                onHeightChange: { model.reportTranscriptHeight($0) }
            )
            .frame(height: model.transcriptHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(L10n.string("dictation.overlay.transcriptAccessibilityLabel"))

            if model.isTruncatedNotice {
                Text(L10n.string("dictation.overlay.audioTruncatedNotice"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.orange)
                    .accessibilityLabel(L10n.string("dictation.overlay.audioTruncatedNotice"))
            }

            actions
        }
        .padding(.horizontal, DictationMetrics.overlayCardHorizontalPadding)
        .padding(.vertical, DictationMetrics.overlayCardVerticalPadding)
        .frame(width: model.width, alignment: .topLeading)
    }

    /// Thẻ lỗi dễ đọc kèm nút Copy (nếu có chữ) và Đóng.
    private var errorCard: some View {
        VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing * 0.75) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.red)
                    .accessibilityHidden(true)
                Text(model.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Text(model.text.isEmpty ? model.state.placeholder : model.text)
                .font(.system(size: 13.5))
                .foregroundStyle(.primary.opacity(0.92))
                .lineLimit(6)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            actions
        }
        .padding(.horizontal, DictationMetrics.overlayCardHorizontalPadding)
        .padding(.vertical, DictationMetrics.overlayCardVerticalPadding)
        .frame(width: model.width, alignment: .topLeading)
    }

    private var controlButtons: some View {
        HStack(spacing: 4) {
            OverlayCircleButton(
                systemName: model.isPaused ? "play.fill" : "pause.fill",
                label: model.isPaused ? L10n.string("dictation.overlay.resumeButton") : L10n.string("dictation.overlay.pauseButton")
            ) { model.onPause?() }
            OverlayCircleButton(
                systemName: "checkmark",
                label: L10n.string("dictation.overlay.insertButton"),
                prominentFill: Color.accentColor
            ) { model.onCommit?() }
            OverlayCircleButton(
                systemName: "xmark",
                label: L10n.string("dictation.overlay.cancelButton")
            ) { model.onCancel?() }
        }
    }

    private var actions: some View {
        HStack(spacing: AppzSettingsMetrics.rowSpacing) {
            if !model.text.isEmpty {
                Button(model.copied ? L10n.string("dictation.overlay.copiedButton") : L10n.string("dictation.overlay.copyButton")) { model.copyToPasteboard() }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.string("dictation.overlay.copyAccessibilityLabel"))
            }
            if model.state == .result, !model.text.isEmpty {
                Button(L10n.string("dictation.overlay.pasteButton")) { model.onPaste?() }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel(L10n.string("dictation.overlay.pasteAccessibilityLabel"))
            }
            Button(L10n.string("dictation.overlay.closeButton")) { model.onDismiss?() }
                .controlSize(.small)
                .buttonStyle(.bordered)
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
            context.coordinator.reportHeight(for: textView, deferUpdate: true)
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
        context.coordinator.reportHeight(for: textView, deferUpdate: true)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onEdit: onEdit, onHeightChange: onHeightChange)
    }

    @MainActor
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
        func reportHeight(for textView: NSTextView, deferUpdate: Bool = false) {
            let height = Self.measuredHeight(textView)
            guard height > 0, abs(height - (lastReportedHeight ?? -.greatestFiniteMagnitude)) > 0.5 else { return }
            lastReportedHeight = height
            if deferUpdate {
                Task { @MainActor [weak self] in
                    self?.onHeightChange?(height)
                }
            } else {
                onHeightChange?(height)
            }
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

/// Panel nổi chỉ nhận keyboard khi user thực sự click vào ô sửa chữ (`allowsKeyFocus`),
/// nhờ đó kéo nền hay bấm nút điều khiển không bao giờ cướp focus khỏi app đích.
@MainActor
final class KeyableFloatingPanel: AppzFloatingPanel {
    var allowsKeyFocus = false
    override var canBecomeKey: Bool { allowsKeyFocus }
}
