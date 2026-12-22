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

        // One-time migration of the persisted engine name to its stable identifier.
        // The legacy name key is left in place for the name-based UI bindings; routing
        // prefers the identifier when present.
        var activeEngineIdentifier = defaults.string(forKey: Key.activeEngineIdentifier)
            .flatMap { TranslationEngineIdentifier(rawValue: $0) }
        let storedEngineName = defaults.string(forKey: Key.activeEngineName)
        if activeEngineIdentifier == nil, let storedEngineName,
           let migrated = TranslationEngineIdentifier(legacyDisplayName: storedEngineName)
        {
            activeEngineIdentifier = migrated
            defaults.set(migrated.rawValue, forKey: Key.activeEngineIdentifier)
        }

        return TranslationManagerSettings(
            activeEngineName: storedEngineName ?? "Google Translate",
            activeEngineIdentifier: activeEngineIdentifier,
            sourceLanguage: Language(rawValue: defaults.string(forKey: Key.sourceLanguage) ?? "") ?? .english,
            targetLanguage: Language(rawValue: defaults.string(forKey: Key.targetLanguage) ?? "") ?? .vietnamese,
            youdaoAppId: credentialStore.string(for: .youdaoAppId) ?? legacyYoudaoAppId,
            youdaoAppKey: credentialStore.string(for: .youdaoAppKey) ?? legacyYoudaoAppKey,
            enableClipboardHistory: defaults.object(forKey: Key.enableClipboardHistory) as? Bool ?? true,
            enableTextFieldPill: defaults.object(forKey: Key.enableTextFieldPill) as? Bool ?? true,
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

    /// Migrates legacy plaintext credentials into the keychain and scrubs the plaintext
    /// copies UNCONDITIONALLY once the keychain holds a value — including when a keychain
    /// value already existed (stale plaintext must not survive or resurrect later).
    /// Returns `false` only when a needed save failed, in which case plaintext is kept
    /// so the credential is not lost.
    @discardableResult
    func migrateLegacyYoudaoCredentials(appId: String, appKey: String) -> Bool {
        let idOK = migrateOne(value: appId, account: .youdaoAppId, legacyKey: Key.youdaoAppId)
        let keyOK = migrateOne(value: appKey, account: .youdaoAppKey, legacyKey: Key.youdaoAppKey)
        return idOK && keyOK
    }

    private func migrateOne(value: String, account: TranslationCredentialStore.Account, legacyKey: String) -> Bool {
        if credentialStore.string(for: account) != nil {
            // Keychain already has the credential: scrub plaintext regardless.
            defaults.removeObject(forKey: legacyKey)
            return true
        }
        guard !value.isEmpty else {
            // Nothing to migrate; still scrub any stale plaintext key.
            defaults.removeObject(forKey: legacyKey)
            return true
        }
        guard credentialStore.set(value, for: account) else { return false }
        defaults.removeObject(forKey: legacyKey)
        return true
    }

    /// Deletes credentials from BOTH the keychain and legacy plaintext defaults, so a
    /// stale plaintext copy can never resurrect a cleared credential on next load.
    @discardableResult
    func clearCredentials() -> Bool {
        let idOK = credentialStore.delete(.youdaoAppId)
        let keyOK = credentialStore.delete(.youdaoAppKey)
        defaults.removeObject(forKey: Key.youdaoAppId)
        defaults.removeObject(forKey: Key.youdaoAppKey)
        return idOK && keyOK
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

    /// Persists a Youdao credential. Returns whether the keychain save succeeded;
    /// callers must not push unsaved credentials into the live engine on failure.
    /// Clearing (`""`) also removes any legacy plaintext copy.
    @discardableResult
    func saveYoudaoAppId(_ value: String) -> Bool {
        saveCredential(value, account: .youdaoAppId, legacyKey: Key.youdaoAppId)
    }

    @discardableResult
    func saveYoudaoAppKey(_ value: String) -> Bool {
        saveCredential(value, account: .youdaoAppKey, legacyKey: Key.youdaoAppKey)
    }

    private func saveCredential(_ value: String, account: TranslationCredentialStore.Account, legacyKey: String) -> Bool {
        let saved = credentialStore.set(value, for: account)
        if saved {
            defaults.removeObject(forKey: legacyKey)
        }
        return saved
    }

    func saveActiveEngineIdentifier(_ identifier: TranslationEngineIdentifier) {
        defaults.set(identifier.rawValue, forKey: Key.activeEngineIdentifier)
    }

    func removeActiveEngineIdentifier() {
        defaults.removeObject(forKey: Key.activeEngineIdentifier)
    }

    enum Key {
        static let activeEngineName = "activeEngineName"
        static let activeEngineIdentifier = "activeEngineIdentifier"
        static let sourceLanguage = "sourceLanguage"
        static let targetLanguage = "targetLanguage"
        static let youdaoAppId = "youdaoAppId"
        static let youdaoAppKey = "youdaoAppKey"
        static let enableClipboardHistory = "enableClipboardHistory"
        static let enableTextFieldPill = "enableTextFieldPill"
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
