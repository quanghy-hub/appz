import Foundation
import Testing

@Suite("DictationAppContext")
struct DictationAppContextTests {
    @Test("Không ép dấu chấm cuối câu trong các app chat, giữ nguyên cho app khác")
    func terminalPeriodPolicyByApp() {
        #expect(!DictationAppContext.shouldAppendTerminalPeriod(bundleID: "com.meta.endo"))
        #expect(!DictationAppContext.shouldAppendTerminalPeriod(bundleID: "ru.keepcoder.Telegram"))
        #expect(!DictationAppContext.shouldAppendTerminalPeriod(bundleID: "com.tinyspeck.slackmacgap"))
        #expect(!DictationAppContext.shouldAppendTerminalPeriod(bundleID: "com.hnc.Discord"))
        #expect(!DictationAppContext.shouldAppendTerminalPeriod(bundleID: "com.apple.MobileSMS"))
        #expect(!DictationAppContext.shouldAppendTerminalPeriod(bundleID: "net.whatsapp.WhatsApp"))
        #expect(!DictationAppContext.shouldAppendTerminalPeriod(bundleID: "com.facebook.archon"))

        #expect(DictationAppContext.shouldAppendTerminalPeriod(bundleID: "com.google.antigravity"))
        #expect(DictationAppContext.shouldAppendTerminalPeriod(bundleID: "net.imput.helium"))
        #expect(DictationAppContext.shouldAppendTerminalPeriod(bundleID: nil))
    }

    @Test("TranscriptPolisher bỏ ép dấu chấm khi appendTerminalPeriod = false nhưng giữ dấu câu có sẵn")
    func polisherRespectsTerminalPeriodFlag() {
        #expect(TranscriptPolisher.clean("cất đồ vào tủ lạnh", appendTerminalPeriod: false) == "Cất đồ vào tủ lạnh")
        #expect(TranscriptPolisher.clean("cất đồ vào tủ lạnh", appendTerminalPeriod: true) == "Cất đồ vào tủ lạnh.")
        #expect(TranscriptPolisher.clean("bạn ăn chưa?", appendTerminalPeriod: false) == "Bạn ăn chưa?")
    }

    @Test("Gộp từ vựng giữ thứ tự user, khử trùng lặp và kẹp trần 100")
    func vocabularyMergesAndCaps() {
        let coding = DictationAppContext.vocabulary(base: ["muse", "CustomTerm"], bundleID: "com.google.antigravity")
        #expect(coding.prefix(2).map(\.self) == ["muse", "CustomTerm"])
        #expect(coding.filter { $0.lowercased() == "muse" }.count == 1)
        #expect(coding.contains("SwiftUI"))
        #expect(coding.contains("TextZ"))

        let chat = DictationAppContext.vocabulary(base: [], bundleID: "ru.keepcoder.Telegram")
        #expect(chat.contains("Telegram"))
        #expect(chat.contains("deadline"))
        #expect(!chat.contains("XcodeGen"))

        let hugeBase = (0 ..< 150).map { "term\($0)" }
        #expect(DictationAppContext.vocabulary(base: hugeBase, bundleID: "com.google.antigravity").count == DictationAppContext.maxVocabularyCount)
    }

    @Test("GroqEngine buildPrompt kèm câu mẫu song ngữ và tôn trọng giới hạn độ dài")
    @MainActor
    func groqPromptFormat() {
        let empty = GroqEngine.buildPrompt(from: [])
        #expect(empty?.contains("tiếng Việt") == true)

        let prompt = GroqEngine.buildPrompt(from: ["TextZ", "Muse", "SwiftUI"])
        #expect(prompt?.contains("TextZ, Muse, SwiftUI") == true)

        let longTerms = (0 ..< 30).map { String(repeating: "a", count: 80) + "\($0)" }
        let capped = GroqEngine.buildPrompt(from: longTerms)
        #expect((capped?.count ?? 0) <= 900)

        let merged = DictationAppContext.vocabulary(base: DictationPreferences.defaultVocabulary, bundleID: "com.google.antigravity")
        let mergedPrompt = GroqEngine.buildPrompt(from: merged)
        #expect(mergedPrompt?.contains("XcodeGen") == true)
        #expect(mergedPrompt?.contains("AXValue") == true)
    }
}
