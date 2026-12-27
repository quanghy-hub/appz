import Foundation

/// Nguồn audio cho controller: bản thật là `AudioRecorder`, test dùng fake không chạm micro.
protocol AudioRecording: AnyObject {
    var onSamples: (@Sendable ([Float]) -> Void)? { get set }
    func start() throws
    func stop()
    func stopAndDrain() -> [Float]
}

extension AudioRecording {
    func stopAndDrain() -> [Float] {
        stop()
        return []
    }
}

extension AudioRecorder: AudioRecording {}

/// Overlay HUD: protocol để controller test được mà không tạo panel/UI thật.
@MainActor
protocol OverlayControlling: AnyObject {
    /// Buffer user đã sửa tay trong HUD; mặc định rỗng (chưa sửa) cho các fake không có UI thật.
    var editedText: String { get }
    /// User đã sửa tay nội dung trong lúc đang nghe hay chưa.
    var isEdited: Bool { get }
    /// Prefix đã commit trong lượt hiện tại để ráp chữ cuối; mặc định rỗng cho fake không có UI thật.
    var committedText: String { get }
    /// Mốc cumulative của engine tại lúc commit để cắt phần đã chốt khỏi final.
    var commitBaseline: String { get }
    /// Toàn bộ chữ đang hiển thị (kể cả sửa tay) cho nút tick dán ngay; mặc định rỗng.
    var currentText: String { get }
    /// Xoá buffer sau khi tick đã dán chữ, neo mốc tại cumulative engine; mặc định bỏ qua.
    func resetAfterTickInsert()
    /// Mốc tick còn hiệu lực hay không: chỉ true khi tick đã dán thành công; mặc định false.
    var tickBaselineActive: Bool { get }
    /// Vô hiệu hoá mốc tick khi dán thất bại để chốt phiên chèn lại toàn bộ final; mặc định bỏ qua.
    func invalidateTickBaseline()
    /// Trả snapshot vào HUD khi chèn bị chặn và HUD còn trống; mặc định bỏ qua.
    func restoreTextIfEmpty(_ text: String)
    /// Tạm ẩn panel trước khi dán bằng ⌘V (tick) để ⌘V tới app đích thay vì HUD; mặc định bỏ qua.
    func suspendForPaste()
    /// Hiện lại panel sau khi dán bằng ⌘V (tick); mặc định bỏ qua.
    func resumeAfterPaste()
    /// Chốt chữ đang hiển thị làm prefix (không dừng phiên nhận diện).
    func commitCurrentText()
    /// Bắt đầu segment nhận diện mới sau pause: bỏ mốc commit, giữ prefix đã chốt.
    func beginNewSegment()
    /// Nhãn engine đang chạy cho hàng điều khiển của HUD.
    func setEngineName(_ name: String)
    /// Đánh dấu tạm dừng/mở lại: HUD đóng băng đồng hồ và sóng âm.
    func setPaused(_ paused: Bool)
    /// Mức âm micro thật (RMS) cho waveform; mặc định bỏ qua ở fake.
    func setMicLevel(_ level: Float)
    /// Nút pause/resume, commit và cancel của HUD gọi về controller.
    func setControlActions(pause: @escaping () -> Void, commit: @escaping () -> Void, cancel: @escaping () -> Void)
    /// Nút Paste ở trạng thái result gọi dán lại vào app đích; mặc định bỏ qua ở fake.
    func setPasteAction(_ paste: @escaping () -> Void)
    func showListening(engine: String?)
    func update(text: String)
    func showProcessing()
    func showResult(
        _ text: String,
        engine: String,
        pasted: Bool,
        latencyMilliseconds: Int?,
        needsAccessibility: Bool
    )
    /// Báo audio đã bị cắt ở trần 5 phút trên HUD kết quả; mặc định bỏ qua ở fake.
    func showTruncatedNotice()
    func showError(_ message: String)
    func hide()
}

extension OverlayControlling {
    var editedText: String { "" }
    var isEdited: Bool { false }
    var committedText: String { "" }
    var commitBaseline: String { "" }
    var currentText: String { "" }

    func resetAfterTickInsert() {}
    var tickBaselineActive: Bool { false }
    func invalidateTickBaseline() {}
    func restoreTextIfEmpty(_: String) {}
    func suspendForPaste() {}
    func resumeAfterPaste() {}

    func showTruncatedNotice() {}
    func commitCurrentText() {}
    func beginNewSegment() {}
    func setEngineName(_: String) {}
    func setPaused(_: Bool) {}
    func setMicLevel(_: Float) {}
    func setControlActions(pause _: @escaping () -> Void, commit _: @escaping () -> Void, cancel _: @escaping () -> Void) {}
    func setPasteAction(_: @escaping () -> Void) {}
}

extension OverlayController: OverlayControlling {}

/// Chèn transcript: protocol để test controller không đụng clipboard hay gửi ⌘V thật.
@MainActor
protocol TextInserting {
    func insert(_ text: String) async -> TextInserter.Outcome
}

/// Bản production: dùng `TextInserter` tĩnh như trước.
@MainActor
struct LiveTextInserter: TextInserting {
    func insert(_ text: String) async -> TextInserter.Outcome {
        await TextInserter.insert(text)
    }
}

/// Tạo engine từ key đã lưu trong Keychain; tách khỏi controller để AppDelegate
/// tiêm vào như một factory closure. `@MainActor` vì các engine thật đều isolated
/// theo MainActor như `DictationSession` gọi factory.
@MainActor
enum DefaultEngineFactory {
    static func makeEngine(
        _ kind: EngineKind,
        geminiModel: String,
        language: DictationLanguageChoice = .auto
    ) -> TranscriptionEngine? {
        switch kind {
        case .gemini:
            guard let key = KeychainStore.read(KeychainStore.account(for: .gemini)), !key.isEmpty else { return nil }
            return GeminiLiveEngine(apiKey: key, model: geminiModel, languageCode: language.code)
        case .groq:
            guard let key = KeychainStore.read(KeychainStore.account(for: .groq)), !key.isEmpty else { return nil }
            return GroqEngine(apiKey: key, language: language.code)
        case .apple:
            return AppleSpeechEngine(locale: language.appleLocale ?? AppleSpeechEngine.defaultLocale)
        }
    }
}
