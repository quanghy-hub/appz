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
    /// Nút Đóng gọi `hide()` (kết quả/lỗi); các nút nghe/dán lại gọi lệnh của controller.
    var onDismiss: (() -> Void)?
    var onPaste: (() -> Void)?
    var onPause: (() -> Void)?
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?

    /// Toàn bộ chữ đang hiển thị. `isCompactCapsule` bật khi đang nghe nhưng chưa có chữ.
    var isCompactCapsule: Bool {
        state == .listening && text.isEmpty
    }

    /// Tên engine ngắn gọn cho badge trên HUD (vd "Gemini Live" → "Gemini").
    var shortEngineName: String {
        guard !engineName.isEmpty else { return "" }
        if engineName.hasPrefix("Gemini") { return "Gemini" }
        if engineName.hasPrefix("Groq") { return "Groq" }
        if engineName.hasPrefix("Apple") { return "Apple" }
        return engineName
    }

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

    /// Cắt tiền tố chung dài nhất (theo Character, không phân biệt hoa/thường) của baseline khỏi text:
    /// engine có thể sửa vài chữ đầu hoặc viết hoa lại đầu câu so với partial cuối nên hasPrefix
    /// chính xác sẽ trượt, để lại toàn bộ cumulative đã dán theo tick gây trùng lặp.
    static func strippingBaseline(_ baseline: String, from text: String) -> (segment: String, stripped: Bool) {
        guard !baseline.isEmpty else { return (text, false) }
        let commonCount = zip(baseline, text).prefix(while: { $0.lowercased() == $1.lowercased() }).count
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
            lastPartialText = newText
        } else if newText.hasPrefix(lastPartialText) {
            let suffix = String(newText.dropFirst(lastPartialText.count))
            // Sau pause+resume, buffer đã sửa nhận segment mới: nối bằng dấu cách như nhánh thường.
            if segmentIsFresh, !suffix.isEmpty, !text.isEmpty, !text.hasSuffix(" "), !suffix.hasPrefix(" ") {
                text += " " + suffix
            } else {
                text += suffix
            }
            lastPartialText = newText
        }
        if !segment.isEmpty { segmentIsFresh = false }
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

    /// Làm mượt mức micro theo đường cong attack nhanh / decay êm để thanh sóng âm không giật.
    func setMicLevel(_ level: Float) {
        let clamped = min(1, max(0, level))
        let gain: Float = clamped > micLevel ? 0.65 : 0.28
        micLevel += (clamped - micLevel) * gain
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
        isEdited = false
        tickBaselineActive = false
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
