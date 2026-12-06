import AppzTranslation
import Foundation

final class TranslationSettingsStore {
    private let defaults: UserDefaults
    private let credentialStore: TranslationCredentialStore

    init(defaults: UserDefaults = .standard, credentialStore: TranslationCredentialStore = .shared) {
        self.defaults = defaults
        self.credentialStore = credentialStore
    }

    func load() -> TranslationManagerSettings {
        let legacyYoudaoAppId = defaults.string(forKey: Key.youdaoAppId) ?? ""
        let legacyYoudaoAppKey = defaults.string(forKey: Key.youdaoAppKey) ?? ""

        return TranslationManagerSettings(
            activeEngineName: defaults.string(forKey: Key.activeEngineName) ?? "Google Translate",
            sourceLanguage: Language(rawValue: defaults.string(forKey: Key.sourceLanguage) ?? "") ?? .english,
            targetLanguage: Language(rawValue: defaults.string(forKey: Key.targetLanguage) ?? "") ?? .vietnamese,
            youdaoAppId: credentialStore.string(for: .youdaoAppId) ?? legacyYoudaoAppId,
            youdaoAppKey: credentialStore.string(for: .youdaoAppKey) ?? legacyYoudaoAppKey,
            enableClipboardHistory: defaults.object(forKey: Key.enableClipboardHistory) as? Bool ?? true,
            clipboardHistoryLimit: defaults.object(forKey: Key.clipboardHistoryLimit) as? Double ?? 100,
            clipzShortcutText: defaults.string(forKey: Key.clipzShortcutText) ?? "option+c",
            clipzCaptureShortcutText: defaults.string(forKey: Key.clipzCaptureShortcutText) ?? "option+shift+c",
            clipzWindowCaptureShortcutText: defaults.string(forKey: Key.clipzWindowCaptureShortcutText) ?? "option+shift+w",
            clipzOCRShortcutText: defaults.string(forKey: Key.clipzOCRShortcutText) ?? "option+shift+o",
            uiDebugCaptureShortcutText: defaults.string(forKey: Key.uiDebugCaptureShortcutText) ?? "option+shift+u",
            uiDebugWindowCaptureShortcutText: defaults.string(forKey: Key.uiDebugWindowCaptureShortcutText) ?? "option+shift+i",
            clipzFontSize: defaults.object(forKey: Key.clipzFontSize) as? Double ?? 14,
            enableSelectionTranslateHotkey: defaults.object(forKey: Key.enableSelectionTranslateHotkey) as? Bool ?? true,
            selectionTranslateShortcutText: defaults.string(forKey: Key.selectionTranslateShortcutText) ?? "option+d",
            searchSelectionShortcutText: defaults.string(forKey: Key.searchSelectionShortcutText) ?? "option+g",
            enableHoverTranslateHotkey: defaults.object(forKey: Key.enableHoverTranslateHotkey) as? Bool ?? false,
            hoverTranslateShortcutText: defaults.string(forKey: Key.hoverTranslateShortcutText) ?? "option+h",
            translationPanelAutoHideSeconds: defaults.object(forKey: Key.translationPanelAutoHideSeconds) as? Double ?? 0,
            showOnlyTranslation: defaults.object(forKey: Key.showOnlyTranslation) as? Bool ?? false,
            autoDetectLanguage: defaults.object(forKey: Key.autoDetectLanguage) as? Bool ?? true,
            offlineTranslationEnabled: defaults.object(forKey: Key.offlineTranslationEnabled) as? Bool ?? false,
            ignoreConcealedClipboardItems: defaults.object(forKey: Key.ignoreConcealedClipboardItems) as? Bool ?? true
        )
    }

    func migrateLegacyYoudaoCredentials(appId: String, appKey: String) {
        if !appId.isEmpty,
           credentialStore.string(for: .youdaoAppId) == nil,
           credentialStore.set(appId, for: .youdaoAppId)
        {
            defaults.removeObject(forKey: Key.youdaoAppId)
        }

        if !appKey.isEmpty,
           credentialStore.string(for: .youdaoAppKey) == nil,
           credentialStore.set(appKey, for: .youdaoAppKey)
        {
            defaults.removeObject(forKey: Key.youdaoAppKey)
        }
    }

    func save(_ value: String, for key: String) {
        defaults.set(value, forKey: key)
    }

    func save(_ value: Bool, for key: String) {
        defaults.set(value, forKey: key)
    }

    func save(_ value: Double, for key: String) {
        defaults.set(value, forKey: key)
    }

    func saveYoudaoAppId(_ value: String) {
        credentialStore.set(value, for: .youdaoAppId)
    }

    func saveYoudaoAppKey(_ value: String) {
        credentialStore.set(value, for: .youdaoAppKey)
    }

    enum Key {
        static let activeEngineName = "activeEngineName"
        static let sourceLanguage = "sourceLanguage"
        static let targetLanguage = "targetLanguage"
        static let youdaoAppId = "youdaoAppId"
        static let youdaoAppKey = "youdaoAppKey"
        static let enableClipboardHistory = "enableClipboardHistory"
        static let clipboardHistoryLimit = "clipboardHistoryLimit"
        static let clipzShortcutText = "clipzShortcutText"
        static let clipzCaptureShortcutText = "clipzCaptureShortcutText"
        static let clipzWindowCaptureShortcutText = "clipzWindowCaptureShortcutText"
        static let clipzOCRShortcutText = "clipzOCRShortcutText"
        static let uiDebugCaptureShortcutText = "uiDebugCaptureShortcutText"
        static let uiDebugWindowCaptureShortcutText = "uiDebugWindowCaptureShortcutText"
        static let clipzFontSize = "clipzFontSize"
        static let enableSelectionTranslateHotkey = "enableSelectionTranslateHotkey"
        static let selectionTranslateShortcutText = "selectionTranslateShortcutText"
        static let searchSelectionShortcutText = "searchSelectionShortcutText"
        static let enableHoverTranslateHotkey = "enableHoverTranslateHotkey"
        static let hoverTranslateShortcutText = "hoverTranslateShortcutText"
        static let translationPanelAutoHideSeconds = "translationPanelAutoHideSeconds"
        static let showOnlyTranslation = "showOnlyTranslation"
        static let autoDetectLanguage = "autoDetectLanguage"
        static let offlineTranslationEnabled = "offlineTranslationEnabled"
        static let ignoreConcealedClipboardItems = "ignoreConcealedClipboardItems"
    }
}
