import Foundation
import Testing

@Suite("TranscriptPolisher")
struct TranscriptPolisherTests {
    @Test("Bỏ từ đệm đầu câu, giữ từ đệm cuối câu")
    func removesLeadingFiller() {
        #expect(TranscriptPolisher.clean("ờ anh review giúp em cái commit này")
            == "Anh review giúp em cái commit này.")
        #expect(TranscriptPolisher.clean("ừ") == "Ừ.")
    }

    @Test("Thay phiên âm theo biên từ")
    func appliesReplacements() {
        let text = TranscriptPolisher.clean(
            "anh push cái côm mít lên",
            replacements: ["côm mít": "commit"]
        )
        #expect(text == "Anh push cái commit lên.")
        // Không thay khi nằm trong một từ dài hơn.
        let untouched = TranscriptPolisher.clean("côm mítx", replacements: ["côm mít": "commit"])
        #expect(untouched.lowercased().contains("côm mítx"))
    }

    @Test("Giữ đúng chữ hoa của thuật ngữ")
    func appliesVocabularyCase() {
        let text = TranscriptPolisher.clean("anh merge lên github", vocabulary: ["GitHub"])
        #expect(text.contains("GitHub"))
        #expect(!text.contains("github"))
    }

    @Test("Không thêm dấu câu khi đã có")
    func keepsExistingPunctuation() {
        #expect(TranscriptPolisher.clean("Xong rồi?") == "Xong rồi?")
    }

    @Test("Thay thế của user chạy trước khi bỏ từ đệm")
    func appliesReplacementsBeforeFillers() {
        let text = TranscriptPolisher.clean("anh ờ nói lại", replacements: ["ờ": "uhm"])
        #expect(text == "Anh uhm nói lại.")
    }

    @Test("Chuẩn hoá NFD cho input, key và value thay thế")
    func normalizesNFDInputAndKeys() {
        let nfdKey = "co\u{0302}m mi\u{0301}t"
        let text = TranscriptPolisher.clean(
            "anh push cái co\u{0302}m mi\u{0301}t lên",
            replacements: [nfdKey: "commit"]
        )
        #expect(text == "Anh push cái commit lên.")

        let nfdValue = "go\u{0323}i"
        let normalizedValue = TranscriptPolisher.clean("anh gọi em", replacements: ["gọi": nfdValue])
        #expect(normalizedValue == "Anh gọi em.")
    }

    @Test("Dấu phẩy/chấm phẩy không phải dấu kết câu")
    func commaAndSemicolonAreNotTerminal() {
        #expect(TranscriptPolisher.clean("Xong rồi,") == "Xong rồi,.")
        #expect(TranscriptPolisher.clean("Xong rồi;") == "Xong rồi;.")
        #expect(TranscriptPolisher.clean("Xong rồi?") == "Xong rồi?")
        #expect(TranscriptPolisher.clean("Xong rồi)") == "Xong rồi)")
    }

    @Test("Giữ nguyên token mixed-case như iOS")
    func preservesMixedCaseToken() {
        #expect(TranscriptPolisher.clean("iOS mới build") == "iOS mới build.")
        #expect(TranscriptPolisher.clean("ios mới build", vocabulary: ["iOS"]) == "iOS mới build.")
    }

    @Test("Thay thế không bắc cầu (A→B, B→C thì A thành B, không thành C)")
    func replacementsAreNotTransitive() {
        let text = TranscriptPolisher.clean(
            "anh côm mít lên",
            replacements: ["côm mít": "commit", "commit": "push"]
        )
        #expect(text == "Anh commit lên.")
    }

    @Test("Từ thường trong vocab vẫn viết hoa đầu câu")
    func lowercaseVocabularyCapitalizesAtSentenceStart() {
        #expect(TranscriptPolisher.clean("meeting lúc 9h", vocabulary: ["meeting"]) == "Meeting lúc 9h.")
    }
}
