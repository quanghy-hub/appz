import AppzHotKey
import Combine
import Foundation

/// Tuỳ chọn người dùng. Mọi thứ lưu trong UserDefaults, trừ API key (Keychain).
@MainActor
final class DictationPreferences: ObservableObject {
    static let shared = DictationPreferences()

    private enum Key {
        static let order = "engineOrder"
        static let vocabulary = "vocabulary"
        static let replacements = "replacements"
        static let geminiModel = "geminiModel"
        static let autoFallback = "autoFallback"
        static let triggerMode = "triggerMode"
        static let hotkey = "hotkeyShortcut"
        static let enabled = "dictation.enabled"
        /// Khoá của `HotkeyChoice` cũ (một phím bổ trợ); chỉ dùng để xoá khi nạp.
        static let legacyHotkey = "hotkey"
    }

    /// ⌃⌥Z: tránh ⌃Space/⌃⌥Space vì macOS dùng để đổi input source.
    static let defaultHotkey = AppzShortcut(modifiers: [.control, .option], keyCode: 6, keyLabel: "Z")

    private let defaults: UserDefaults

    /// Opt-in: dictation (hotkey monitor, mic/speech prompts) stays off until user enables it.
    @Published var enabled: Bool {
        didSet { defaults.set(enabled, forKey: Key.enabled) }
    }

    @Published var engineOrder: [EngineKind] {
        didSet { saveOrder() }
    }

    /// Thuật ngữ tiếng Anh muốn engine ưu tiên (commit, deploy, deadline...).
    @Published var vocabulary: [String] {
        didSet { defaults.set(vocabulary, forKey: Key.vocabulary) }
    }

    /// Sửa phiên âm: "côm mít" → "commit".
    @Published var replacements: [String: String] {
        didSet { defaults.set(replacements, forKey: Key.replacements) }
    }

    @Published var geminiModel: String {
        didSet { defaults.set(geminiModel, forKey: Key.geminiModel) }
    }

    @Published var autoFallback: Bool {
        didSet { defaults.set(autoFallback, forKey: Key.autoFallback) }
    }

    /// Mặc định nhấn-thả để bật/tắt, không phải giữ phím.
    @Published var triggerMode: TriggerMode {
        didSet { defaults.set(triggerMode.rawValue, forKey: Key.triggerMode) }
    }

    /// Tổ hợp phím kích hoạt; `nil` là tắt phím tắt (chỉ dùng menu bar).
    @Published var hotkey: AppzShortcut? {
        didSet {
            if let hotkey, !hotkey.isValidGlobalHotKey {
                // Không bao giờ lưu phím đơn: gõ chữ thường sẽ kích hoạt ngoài ý muốn.
                self.hotkey = nil
                return
            }
            guard let hotkey else {
                // Chuỗi rỗng = user đã tắt phím tắt (khác với "chưa từng đặt" ⇒ dùng mặc định).
                defaults.set("", forKey: Key.hotkey)
                return
            }
            defaults.set(hotkey.storageString, forKey: Key.hotkey)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.bool(forKey: Key.enabled)
        let storedOrder = (defaults.array(forKey: Key.order) as? [String]) ?? []
        let decoded = storedOrder.compactMap(EngineKind.init(rawValue:))
        let missing = EngineKind.allCases.filter { !decoded.contains($0) }
        engineOrder = decoded + missing
        vocabulary = defaults.stringArray(forKey: Key.vocabulary) ?? Self.defaultVocabulary
        replacements = (defaults.dictionary(forKey: Key.replacements) as? [String: String]) ?? [:]
        geminiModel = defaults.string(forKey: Key.geminiModel) ?? "gemini-3.5-transcribe-live"
        autoFallback = defaults.object(forKey: Key.autoFallback) as? Bool ?? true
        triggerMode = defaults.string(forKey: Key.triggerMode)
            .flatMap(TriggerMode.init(rawValue:)) ?? .toggle
        // Bỏ khoá của HotkeyChoice cũ để bản cài trước không còn đọc nhầm phím đơn.
        defaults.removeObject(forKey: Key.legacyHotkey)
        // Có khoá nhưng parse ra nil (chuỗi rỗng) = phím tắt đã bị tắt.
        if let stored = defaults.string(forKey: Key.hotkey) {
            hotkey = AppzShortcut.parseGlobalHotKey(stored)
        } else {
            hotkey = Self.defaultHotkey
        }
    }

    static let defaultVocabulary = [
        "TextZ", "Muse", "Antigravity", "Helium", "Gemini", "Groq", "Telegram",
        "Swift", "SwiftUI", "Xcode", "API", "PR",
        "commit", "push", "merge", "branch", "pull request", "repo", "deploy",
        "staging", "production", "release", "review", "build", "debug", "refactor",
        "config", "setup", "update", "database", "query", "endpoint", "server",
        "frontend", "backend", "component", "function", "prompt", "docker",
        "deadline", "feature", "pipeline", "terminal", "GitHub", "meeting", "file", "OK"
    ]

    /// Thứ tự engine thực tế: bỏ engine thiếu key khi user chọn auto fallback.
    /// Quyết định thuần nằm ở `EngineSelection` (DictationCore).
    func resolvedOrder(hasKey: (EngineKind) -> Bool) -> [EngineKind] {
        EngineSelection.resolvedOrder(engineOrder, hasKey: hasKey)
    }

    func move(_ kind: EngineKind, by offset: Int) {
        guard let index = engineOrder.firstIndex(of: kind) else { return }
        let target = index + offset
        guard engineOrder.indices.contains(target) else { return }
        engineOrder.swapAt(index, target)
    }

    func resetOrder() {
        engineOrder = [.gemini, .groq, .apple]
    }

    private func saveOrder() {
        defaults.set(engineOrder.map(\.rawValue), forKey: Key.order)
    }
}
