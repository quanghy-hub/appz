import Foundation
import Testing

@Suite("ReplacementRules")
struct ReplacementRulesTests {
    @Test("Parse luật toàn cục, bỏ dòng trống và dòng không có mũi tên")
    func parsesGlobalRules() {
        let text = """
        côm mít -> commit
        cơ quát -> Groq

        dòng này không có luật
        -> thiếu vế trái
        """
        #expect(ReplacementRules.parseGlobal(text) == ["côm mít": "commit", "cơ quát": "Groq"])
    }

    @Test("Serialize toàn cục sắp xếp theo khoá và round-trip được")
    func serializesGlobalRulesSorted() {
        let rules = ["cơ quát": "Groq", "côm mít": "commit"]
        let serialized = ReplacementRules.serializeGlobal(rules)
        #expect(serialized == "côm mít -> commit\ncơ quát -> Groq")
        #expect(ReplacementRules.parseGlobal(serialized) == rules)
    }

    @Test("Parse luật theo app, bỏ dòng thiếu bundle id")
    func parsesPerAppRules() {
        let text = """
        com.tinyspeck.slackmacgap | đê lộc -> deploy
        com.tinyspeck.slackmacgap | cơ quát -> Groq
        | thiếu bundle -> bỏ qua
        côm mít -> commit
        """
        #expect(ReplacementRules.parsePerApp(text) == [
            "com.tinyspeck.slackmacgap": ["đê lộc": "deploy", "cơ quát": "Groq"]
        ])
    }

    @Test("Serialize theo app sắp xếp theo bundle rồi khoá và round-trip được")
    func serializesPerAppRulesSorted() {
        let rules: [String: [String: String]] = [
            "b.app": ["x": "y"],
            "a.app": ["m": "n", "a": "b"]
        ]
        let serialized = ReplacementRules.serializePerApp(rules)
        #expect(serialized == "a.app | a -> b\na.app | m -> n\nb.app | x -> y")
        #expect(ReplacementRules.parsePerApp(serialized) == rules)
    }

    @Test("Luật theo app thắng luật toàn cục khi trùng khoá")
    func mergedPerAppWins() {
        let base = ["côm mít": "commit", "cơ quát": "Groq"]
        let app = ["com.example.chat": ["côm mít": "comit"]]
        #expect(ReplacementRules.merged(base: base, appReplacements: app, bundleID: "com.example.chat")
            == ["côm mít": "comit", "cơ quát": "Groq"])
        #expect(ReplacementRules.merged(base: base, appReplacements: app, bundleID: "com.other") == base)
        #expect(ReplacementRules.merged(base: base, appReplacements: app, bundleID: nil) == base)
    }
}
