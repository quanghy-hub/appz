import SwiftUI
import Testing

@Suite("OverlayModel")
@MainActor
struct OverlayModelTests {
    @Test("Capsule gọn chỉ bật khi đang nghe và chưa có chữ")
    func compactCapsuleToggle() {
        let model = OverlayModel()
        #expect(!model.isCompactCapsule)

        model.show(state: .listening, title: "Gemini Live", text: "", tint: .red)
        #expect(model.isCompactCapsule)

        model.updateText("Alo")
        #expect(!model.isCompactCapsule)

        model.show(state: .processing, title: "Processing", text: "", tint: .orange)
        #expect(!model.isCompactCapsule)
    }

    @Test("shortEngineName rút gọn nhãn engine cho badge")
    func shortEngineNames() {
        let model = OverlayModel()
        model.setEngineName("Gemini Live")
        #expect(model.shortEngineName == "Gemini")
        model.setEngineName("Groq Whisper")
        #expect(model.shortEngineName == "Groq")
        model.setEngineName("Apple (offline)")
        #expect(model.shortEngineName == "Apple")
        model.setEngineName("")
        #expect(model.shortEngineName == "")
    }

    @Test("setMicLevel làm mượt attack nhanh / decay chậm và kẹp [0, 1]")
    func micLevelSmoothing() {
        let model = OverlayModel()
        model.setMicLevel(2.0)
        #expect(model.micLevel > 0.5 && model.micLevel < 1.0)
        let peak = model.micLevel
        model.setMicLevel(0.0)
        #expect(model.micLevel > 0 && model.micLevel < peak)
    }

    @Test("strippingBaseline so khớp không phân biệt hoa/thường và hide xoá cờ edit/tick")
    func baselineAndHideReset() {
        let stripped = OverlayModel.strippingBaseline("hello world", from: "Hello world tiếp theo")
        #expect(stripped.stripped)
        #expect(stripped.segment == " tiếp theo")

        let model = OverlayModel()
        model.show(state: .listening, title: "Gemini", text: "", tint: .red)
        model.updateText("xin chào")
        model.markEdited("xin chào sửa tay")
        model.updateText("câu khác viết lại hoàn toàn")
        // Rewrite không khớp prefix khi đã sửa tay không được xoá buffer hoặc phá mốc cũ.
        #expect(model.text == "xin chào sửa tay")
        model.updateText("xin chào thêm")
        #expect(model.text == "xin chào sửa tay thêm")

        model.resetAfterTickInsert()
        #expect(model.tickBaselineActive)
        model.hide()
        #expect(!model.isEdited)
        #expect(!model.tickBaselineActive)
    }
}
