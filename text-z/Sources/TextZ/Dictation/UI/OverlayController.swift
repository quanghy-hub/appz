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
        case .listening: L10n.string("dictation.overlay.listeningPlaceholder")
        case .processing: L10n.string("dictation.overlay.processingPlaceholder")
        case .hidden, .result, .error: ""
        }
    }

    /// Kết quả, lỗi và đang nghe nhận chuột: đang nghe để user click vào sửa chữ trước khi chốt.
    var acceptsMouse: Bool {
        self == .listening || self == .result || self == .error
    }

    /// Trạng thái đọc cho VoiceOver.
    var accessibilityDescription: String {
        switch self {
        case .hidden: L10n.string("dictation.overlay.accessibility.hidden")
        case .listening: L10n.string("dictation.overlay.accessibility.listening")
        case .processing: L10n.string("dictation.overlay.accessibility.processing")
        case .result: L10n.string("dictation.overlay.accessibility.result")
        case .error: L10n.string("dictation.overlay.accessibility.error")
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
    /// Audio của lượt kết quả đã bị cắt ở trần 5 phút: hiện dòng báo cắt ở trạng thái result.
    @Published private(set) var isTruncatedNotice = false
    /// Chiều rộng do controller kẹp theo `visibleFrame`; view không tự khai lại số đo.
    @Published var width = AppzPanelMetrics.overlayWidth
    /// Chiều cao panel do controller đặt theo chiều cao transcript (kẹp [initial, 340]);
    /// mặc định là chiều cao khởi tạo của panel.
    @Published var panelHeight: CGFloat = AppzPanelMetrics.overlayMinimumHeight
    /// Chiều cao ô chữ đang hiện; controller kẹp theo nội dung đo được từ text view.
    @Published var transcriptHeight: CGFloat = 28
    /// Text view báo chiều cao nội dung mới để controller tính lại panelHeight.
    var onTranscriptHeightChange: ((CGFloat) -> Void)?
    /// Đã copy nội dung bằng nút trong panel.
    @Published private(set) var copied = false
    /// User đã sửa tay nội dung trong lúc đang nghe: từ đây text là buffer của user,
    /// partial chỉ được nối thêm phần mới thay vì thay toàn bộ.
    @Published private(set) var isEdited = false
    /// Partial gần nhất engine gửi (trước khi merge với lần sửa của user).
    private var lastPartialText = ""
    /// Prefix đã chốt trong lượt này (commit/pause): hiển thị trước, partial mới nối sau.
    /// Chỉ sống trong phiên nghe, không lưu xuống settings.
    @Published private(set) var committedText = ""
    /// Cumulative partial của engine tại lúc commit: partial sau đó chỉ lấy phần vượt mốc này.
    private(set) var commitBaseline = ""
    /// Mốc tick đang còn hiệu lực: chỉ khi dán tick thật sự thành công (.pasted) mới cắt
    /// mốc này khỏi final khi chốt phiên; dán thất bại thì vô hiệu hoá mốc để không mất chữ.
    var tickBaselineActive = false
    /// Phần segment của partial gần nhất (đã cắt mốc commit nếu cùng luồng).
    private(set) var lastSegmentPartial = ""
    /// Segment đầu của luồng engine mới sau pause: nối bằng dấu cách, không nối liền chữ.
    private var segmentIsFresh = false
    /// Đang tạm dừng nhận diện (pause): timer đóng băng, waveform/màu chữ mờ đi.
    @Published private(set) var isPaused = false
    /// Nhãn engine đang chạy (Apple/Gemini/Groq) do controller đặt qua `setEngineName`.
    @Published private(set) var engineName = ""
    /// Mức âm micro thật (RMS 0...1) từ các buffer đã thu; waveform chỉ đọc số này.
    @Published private(set) var micLevel: Float = 0
    /// Thời gian đã tích lũy trước đoạn đang chạy (timer đóng băng khi paused).
    private var accumulatedDuration: TimeInterval = 0
    private var timerSegmentStart: Date?
    /// Nút Đóng gọi `hide()` (kết quả/lỗi); các nút nghe gọi lệnh của controller.
    var onDismiss: (() -> Void)?
    var onPause: (() -> Void)?
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?

    /// Toàn bộ chữ đang hiển thị. `text` giữ nguyên vai trò cũ để các test hiện có đọc/gán như trước.
    var displayText: String { text }

    /// Vùng chữ partial chưa commit ở cuối chuỗi hiển thị (để tô mờ); nil khi không còn phần nào.
    var partialRange: Range<String.Index>? {
        guard !text.isEmpty else { return nil }
        guard !committedText.isEmpty, text.hasPrefix(committedText) else {
            return text.startIndex ..< text.endIndex
        }
        var segmentStart = text.index(text.startIndex, offsetBy: committedText.count, limitedBy: text.endIndex) ?? text.endIndex
        // Dấu cách nối segment mới không thuộc phần partial.
        if segmentStart < text.endIndex, text[segmentStart] == " " {
            segmentStart = text.index(after: segmentStart)
        }
        guard segmentStart < text.endIndex else { return nil }
        return segmentStart ..< text.endIndex
    }

    /// Ghép prefix đã commit với đoạn mới: cùng luồng thì nối liền (tiếp tục từ/câu),
    /// luồng mới (sau pause) thì nối bằng một dấu cách khi cả hai đều có chữ.
    static func joined(committedText: String, segment: String, sameStream: Bool) -> String {
        guard !committedText.isEmpty else { return segment }
        guard !segment.isEmpty else { return committedText }
        if sameStream { return committedText + segment }
        if committedText.hasSuffix(" ") || segment.hasPrefix(" ") { return committedText + segment }
        return committedText + " " + segment
    }

    /// Cắt tiền tố chung dài nhất (theo Character) của baseline khỏi text:
    /// engine có thể sửa vài chữ đầu so với partial cuối nên hasPrefix chính xác sẽ trượt,
    /// để lại toàn bộ cumulative đã dán theo tick gây trùng lặp.
    static func strippingBaseline(_ baseline: String, from text: String) -> (segment: String, stripped: Bool) {
        guard !baseline.isEmpty else { return (text, false) }
        let commonCount = zip(baseline, text).prefix(while: { $0 == $1 }).count
        return (String(text.dropFirst(commonCount)), commonCount > 0)
    }

    func show(state: OverlayState, title: String, text: String, tint: Color, caption: String = "") {
        self.state = state
        self.title = title
        self.text = text
        self.tint = tint
        self.caption = caption
        copied = false
        if state != .result {
            isTruncatedNotice = false
        }
        // Kết quả/lỗi đã chốt xong: không còn phần partial nào để tô mờ hay cắt mốc nữa.
        // (Processing giữ nguyên commit để controller ráp chữ cuối khi chốt.)
        if state == .result || state == .error {
            committedText = ""
            commitBaseline = ""
            lastSegmentPartial = ""
            segmentIsFresh = false
        }
    }

    /// Chỉ nhận text mới khi còn đang nghe: kết quả/lỗi đã chốt thì không bị partial cũ vẽ đè.
    /// Merge khi đã sửa tay: partial nối tiếp partial trước thì chỉ lấy phần mới thêm vào cuối
    /// buffer của user; partial không nối tiếp (engine viết lại) thì bỏ qua để không xoá sửa chữa.
    func updateText(_ newText: String) {
        guard state == .listening else { return }
        // Cùng luồng sau commit: chỉ lấy phần vượt mốc đã chốt; luồng mới lấy nguyên cumulative.
        let strippedBaseline = Self.strippingBaseline(commitBaseline, from: newText)
        var segment = strippedBaseline.segment
        var sameStream = strippedBaseline.stripped
        lastSegmentPartial = segment
        if !isEdited {
            text = Self.joined(committedText: committedText, segment: segment, sameStream: sameStream && !segmentIsFresh)
        } else if newText.hasPrefix(lastPartialText) {
            let suffix = String(newText.dropFirst(lastPartialText.count))
            // Sau pause+resume, buffer đã sửa nhận segment mới: nối bằng dấu cách như nhánh thường.
            if segmentIsFresh, !suffix.isEmpty, !text.isEmpty, !text.hasSuffix(" "), !suffix.hasPrefix(" ") {
                text += " " + suffix
            } else {
                text += suffix
            }
        }
        if !segment.isEmpty { segmentIsFresh = false }
        lastPartialText = newText
    }

    /// Chốt toàn bộ chữ đang hiển thị làm prefix: từ đây partial chỉ được nối thêm phía sau.
    func commit() {
        committedText = text
        commitBaseline = lastPartialText
    }

    /// Sau tick HUD đã dán chữ ra app đích: xoá buffer để câu mới bắt đầu trống,
    /// mốc commit neo tại cumulative của engine để partial kế tiếp chỉ đóng góp
    /// phần lời sau tick — phần đã dán không hiện lại hay bị chèn lần nữa khi chốt cuối.
    func resetAfterTickInsert() {
        text = ""
        committedText = ""
        commitBaseline = lastPartialText
        tickBaselineActive = true
        lastSegmentPartial = ""
        isEdited = false
        segmentIsFresh = false
    }

    /// Dán tick thất bại: bỏ mốc tick để chốt phiên chèn lại toàn bộ final của engine,
    /// thay vì cắt mất chunk đã không được dán.
    func invalidateTickBaseline() {
        commitBaseline = ""
        committedText = ""
        tickBaselineActive = false
    }

    /// Chèn bị chặn (blocked): trả snapshot vào HUD nếu user chưa nói tiếp/gõ gì mới.
    func restoreTextIfEmpty(_ snapshot: String) {
        guard text.isEmpty, !snapshot.isEmpty else { return }
        text = snapshot
        isEdited = true
    }

    /// Bắt đầu luồng nhận diện mới sau pause: bỏ mốc commit nhưng giữ prefix đã chốt.
    func newSegment() {
        commitBaseline = ""
        lastSegmentPartial = ""
        lastPartialText = ""
        segmentIsFresh = true
    }

    /// User gõ/sửa trực tiếp trong HUD: text trở thành buffer của user và được giữ tới lúc chốt.
    func markEdited(_ edited: String) {
        text = edited
        isEdited = true
        // Sửa/xoá trong phần đã commit: cả chuỗi sửa thành segment mới, bỏ prefix đã chốt.
        // Sửa sau prefix: phần sau prefix là segment của user, prefix vẫn giữ nguyên.
        guard !committedText.isEmpty else { return }
        if edited.hasPrefix(committedText) {
            var segment = edited.dropFirst(committedText.count)
            if segment.hasPrefix(" ") { segment = segment.dropFirst() }
            lastSegmentPartial = String(segment)
        } else {
            committedText = ""
            commitBaseline = ""
            lastSegmentPartial = edited
            segmentIsFresh = false
        }
    }

    /// Đánh dấu lượt kết quả vừa hiện đã bị cắt ở trần 5 phút.
    func markTruncatedNotice() {
        isTruncatedNotice = true
    }

    /// Bắt đầu lượt nghe mới: xoá buffer đã sửa và mốc partial của lượt trước.
    func resetForSession() {
        text = ""
        isTruncatedNotice = false
        isEdited = false
        lastPartialText = ""
        committedText = ""
        commitBaseline = ""
        lastSegmentPartial = ""
        segmentIsFresh = false
        isPaused = false
        micLevel = 0
        accumulatedDuration = 0
        timerSegmentStart = Date()
        panelHeight = AppzPanelMetrics.overlayMinimumHeight
        transcriptHeight = 28
    }

    /// Đóng băng/mở lại đồng hồ + tắt waveform khi pause.
    func setPaused(_ paused: Bool) {
        guard isPaused != paused else { return }
        if paused {
            if let timerSegmentStart {
                accumulatedDuration += max(0, Date().timeIntervalSince(timerSegmentStart))
            }
            timerSegmentStart = nil
            isPaused = true
            micLevel = 0
        } else {
            timerSegmentStart = Date()
            isPaused = false
        }
    }

    func setEngineName(_ name: String) {
        engineName = name
    }

    /// Chuyển chiều cao nội dung text view đo được tới controller để panel cao theo chữ.
    func reportTranscriptHeight(_ height: CGFloat) {
        onTranscriptHeightChange?(height)
    }

    func setMicLevel(_ level: Float) {
        micLevel = min(1, max(0, level))
    }

    /// Thời gian nghe đã trôi (không tính lúc paused) tại một mốc cho trước.
    func elapsed(at date: Date = Date()) -> TimeInterval {
        accumulatedDuration + (timerSegmentStart.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }

    /// Nhãn đồng hồ `mm:ss` cho HUD.
    static func timerLabel(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    func hide() {
        state = .hidden
        text = ""
        caption = ""
        isTruncatedNotice = false
        copied = false
        committedText = ""
        commitBaseline = ""
        lastSegmentPartial = ""
        lastPartialText = ""
        segmentIsFresh = false
        isPaused = false
        engineName = ""
        micLevel = 0
        accumulatedDuration = 0
        timerSegmentStart = nil
    }

    /// Copy nội dung đang hiện rồi đổi nhãn nút thành "Đã copy".
    func copyToPasteboard() {
        guard !text.isEmpty else { return }
        ClipboardTextWriter.write(text)
        copied = true
    }
}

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
            height: bindsPanelHeight && (model.state == .listening || model.state == .result) ? model.panelHeight : nil,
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
        if model.state == .listening && !model.isPaused {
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
        panel.orderOut(nil)
    }

    /// Tick dán ⌘V: panel vừa thành key window khi click ✓ nên phải resign key + orderOut
    /// trước khi chèn, nếu không ⌘V sẽ rơi vào ô sửa chữ của HUD thay vì app đích.
    func suspendForPaste() {
        DebugLog.write("[dictation] tick: suspend panel for paste")
        panel.resignKey()
        panel.orderOut(nil)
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

    // MARK: - Hiển thị

    /// Text view báo chiều cao nội dung: panel cao theo chữ (kẹp [initial, 340],
    /// cho co lại khi chữ ngắn), giữ nguyên góc trên-trái của panel đang hiện.
    private func handleTranscriptHeightChange(_ textHeight: CGFloat) {
        let maxTextHeight = max(Self.initialTextAreaHeight, Self.maximumPanelHeight - chromeHeight)
        let cappedTextHeight = min(max(textHeight, Self.initialTextAreaHeight), maxTextHeight)
        if abs(model.transcriptHeight - cappedTextHeight) > 0.5 {
            model.transcriptHeight = cappedTextHeight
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
        let fitting = hostingView.fittingSize
        let height: CGFloat
        switch model.state {
        case .listening, .result:
            // Chiều cao do `panelHeight` (theo chiều cao chữ) quyết định; fitting chỉ để tham chiếu.
            height = model.panelHeight
        case .processing, .error, .hidden:
            // Không có ô chữ: cao theo nội dung tự nhiên, đồng bộ ngược vào `panelHeight`
            // để lần hiện ô chữ kế tiếp bắt đầu từ chiều cao vừa rồi.
            height = fitting.height
            model.panelHeight = min(max(fitting.height, AppzPanelMetrics.overlayMinimumHeight), Self.maximumPanelHeight)
        }
        let clampedHeight = min(
            max(height, AppzPanelMetrics.overlayMinimumHeight),
            min(Self.maximumPanelHeight, maximumHeight(in: visible))
        )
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
