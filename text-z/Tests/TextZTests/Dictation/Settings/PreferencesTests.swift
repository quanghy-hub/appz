import AppzHotKey
import Foundation
import Testing

@Suite("Preferences")
@MainActor
struct PreferencesTests {
    @Test("Thứ tự engine được lưu và đọc lại, engine mới tự thêm vào cuối")
    func persistsOrder() throws {
        let suite = "TextZTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = DictationPreferences(defaults: defaults)
        prefs.engineOrder = [.groq, .gemini, .apple]
        let reloaded = DictationPreferences(defaults: defaults)
        #expect(reloaded.engineOrder == [.groq, .gemini, .apple])

        // Engine thiếu key bị loại khỏi thứ tự chạy.
        #expect(prefs.resolvedOrder(hasKey: { $0 == .groq }) == [.groq, .apple])
    }

    @Test("Mặc định bấm-thả để bật/tắt, và lưu lại lựa chọn")
    func persistsTriggerMode() throws {
        let suite = "TextZTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = DictationPreferences(defaults: defaults)
        #expect(prefs.triggerMode == .toggle)

        prefs.triggerMode = .hold
        #expect(DictationPreferences(defaults: defaults).triggerMode == .hold)
    }

    @Test("Phím tắt mặc định là Control+Option+Z, khoá cũ của HotkeyChoice bị xoá")
    func loadsDefaultHotkey() throws {
        let suite = "TextZTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        // Bản cài cũ lưu phím đơn dưới khoá "hotkey"; nạp xong phải bỏ khoá đó.
        defaults.set("rightOption", forKey: "hotkey")

        let prefs = DictationPreferences(defaults: defaults)
        #expect(prefs.hotkey == AppzShortcut(modifiers: [.control, .option], keyCode: 6, keyLabel: "Z"))
        #expect(defaults.string(forKey: "hotkey") == nil)
    }

    @Test("Phím tắt thiếu modifier bị từ chối để gõ chữ thường không kích hoạt app")
    func rejectsModifierlessHotkey() throws {
        let suite = "TextZTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = DictationPreferences(defaults: defaults)
        prefs.hotkey = AppzShortcut(modifiers: [], keyCode: 6, keyLabel: "Z")

        #expect(prefs.hotkey == nil)
    }

    @Test("Đổi phím tắt thì lưu lại được, đặt nil là tắt phím tắt")
    func persistsHotkey() throws {
        let suite = "TextZTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = DictationPreferences(defaults: defaults)
        let custom = AppzShortcut(modifiers: [.command, .shift], keyCode: 0, keyLabel: "A")
        prefs.hotkey = custom
        #expect(DictationPreferences(defaults: defaults).hotkey == custom)

        prefs.hotkey = nil
        #expect(DictationPreferences(defaults: defaults).hotkey == nil)
    }

    @Test("Ngôn ngữ dictation mặc định tự nhận diện, lưu và đọc lại được lựa chọn")
    func persistsDictationLanguage() throws {
        let suite = "TextZTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = DictationPreferences(defaults: defaults)
        #expect(prefs.dictationLanguage == .auto)
        #expect(prefs.dictationLanguage.code == nil)
        #expect(prefs.dictationLanguage.appleLocale == nil)

        prefs.dictationLanguage = .vietnamese
        let reloaded = DictationPreferences(defaults: defaults)
        #expect(reloaded.dictationLanguage == .vietnamese)
        #expect(reloaded.dictationLanguage.code == "vi")
        #expect(reloaded.dictationLanguage.appleLocale == Locale(identifier: "vi_VN"))
    }

    @Test("Luật theo app được lưu và đọc lại được")
    func persistsAppReplacements() throws {
        let suite = "TextZTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = DictationPreferences(defaults: defaults)
        #expect(prefs.appReplacements.isEmpty)

        prefs.appReplacements = ["com.example.chat": ["côm mít": "comit"]]
        #expect(DictationPreferences(defaults: defaults).appReplacements
            == ["com.example.chat": ["côm mít": "comit"]])
    }

    @Test("Ring-buffer câu gần nhất: cắt khoảng trắng, bỏ trùng liên tiếp, trần 20 và lưu được")
    func recentTranscriptsRingBuffer() throws {
        let suite = "TextZTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = DictationPreferences(defaults: defaults)
        prefs.recordRecentTranscript("  câu một  ")
        prefs.recordRecentTranscript("câu một")
        prefs.recordRecentTranscript("   ")
        prefs.recordRecentTranscript("câu hai")
        #expect(prefs.recentTranscripts == ["câu hai", "câu một"])

        for index in 2 ..< 30 {
            prefs.recordRecentTranscript("câu \(index)")
        }
        #expect(prefs.recentTranscripts.count == ReplacementRules.maxRecentTranscripts)
        #expect(prefs.recentTranscripts.first == "câu 29")
        #expect(DictationPreferences(defaults: defaults).recentTranscripts == prefs.recentTranscripts)

        prefs.clearRecentTranscripts()
        #expect(DictationPreferences(defaults: defaults).recentTranscripts.isEmpty)
    }

    @Test("Reset về mặc định: phím tắt, trigger, ngôn ngữ, model và thứ tự engine; giữ nguyên từ vựng")
    func resetToDefaultsKeepsVocabulary() throws {
        let suite = "TextZTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = DictationPreferences(defaults: defaults)
        prefs.hotkey = AppzShortcut(modifiers: [.command, .shift], keyCode: 0, keyLabel: "A")
        prefs.triggerMode = .hold
        prefs.dictationLanguage = .vietnamese
        prefs.geminiModel = "some-other-model"
        prefs.engineOrder = [.apple, .groq, .gemini]
        let vocabularyBefore = prefs.vocabulary

        prefs.resetToDefaults()

        #expect(prefs.hotkey == DictationPreferences.defaultHotkey)
        #expect(prefs.triggerMode == .toggle)
        #expect(prefs.dictationLanguage == .auto)
        #expect(prefs.geminiModel == DictationPreferences.defaultGeminiModel)
        #expect(prefs.engineOrder == [.gemini, .groq, .apple])
        #expect(prefs.vocabulary == vocabularyBefore)
    }
}
