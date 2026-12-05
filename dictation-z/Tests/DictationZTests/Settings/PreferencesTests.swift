import AppzHotKey
import Foundation
import Testing

@Suite("Preferences")
@MainActor
struct PreferencesTests {
    @Test("Thứ tự engine được lưu và đọc lại, engine mới tự thêm vào cuối")
    func persistsOrder() throws {
        let suite = "DictationZTests-\(UUID().uuidString)"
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
        let suite = "DictationZTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = DictationPreferences(defaults: defaults)
        #expect(prefs.triggerMode == .toggle)

        prefs.triggerMode = .hold
        #expect(DictationPreferences(defaults: defaults).triggerMode == .hold)
    }

    @Test("Phím tắt mặc định là Control+Option+Z, khoá cũ của HotkeyChoice bị xoá")
    func loadsDefaultHotkey() throws {
        let suite = "DictationZTests-\(UUID().uuidString)"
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
        let suite = "DictationZTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = DictationPreferences(defaults: defaults)
        prefs.hotkey = AppzShortcut(modifiers: [], keyCode: 6, keyLabel: "Z")

        #expect(prefs.hotkey == nil)
    }

    @Test("Đổi phím tắt thì lưu lại được, đặt nil là tắt phím tắt")
    func persistsHotkey() throws {
        let suite = "DictationZTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = DictationPreferences(defaults: defaults)
        let custom = AppzShortcut(modifiers: [.command, .shift], keyCode: 0, keyLabel: "A")
        prefs.hotkey = custom
        #expect(DictationPreferences(defaults: defaults).hotkey == custom)

        prefs.hotkey = nil
        #expect(DictationPreferences(defaults: defaults).hotkey == nil)
    }
}
