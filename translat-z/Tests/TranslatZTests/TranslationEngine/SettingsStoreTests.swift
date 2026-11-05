import Foundation
@testable import TranslatZ
import XCTest

final class SettingsStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var backend: InMemorySecretBackend!
    private var credentialStore: TranslationCredentialStore!
    private var store: TranslationSettingsStore!

    override func setUp() {
        super.setUp()
        suiteName = "test.settings.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        backend = InMemorySecretBackend()
        credentialStore = TranslationCredentialStore(service: "test.service.\(UUID().uuidString)", backend: backend)
        store = TranslationSettingsStore(defaults: defaults, credentialStore: credentialStore)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        backend = nil
        credentialStore = nil
        store = nil
        super.tearDown()
    }

    func testLoadDefaultSettings() {
        let settings = store.load()
        XCTAssertEqual(settings.activeEngineName, "Google Translate")
        XCTAssertEqual(settings.sourceLanguage, .english)
        XCTAssertEqual(settings.targetLanguage, .vietnamese)
        XCTAssertEqual(settings.youdaoAppId, "")
        XCTAssertEqual(settings.youdaoAppKey, "")
        XCTAssertTrue(settings.enableClipboardHistory)
        XCTAssertTrue(settings.ignoreConcealedClipboardItems)
        XCTAssertEqual(settings.clipboardHistoryLimit, 100)
        XCTAssertEqual(settings.clipzShortcutText, "option+c")
        XCTAssertEqual(settings.clipzCaptureShortcutText, "option+shift+c")
        XCTAssertEqual(settings.clipzWindowCaptureShortcutText, "option+shift+w")
        XCTAssertEqual(settings.clipzOCRShortcutText, "option+shift+o")
        XCTAssertEqual(settings.uiDebugCaptureShortcutText, "option+shift+u")
        XCTAssertEqual(settings.uiDebugWindowCaptureShortcutText, "option+shift+i")
        XCTAssertEqual(settings.clipzFontSize, 14)
        XCTAssertTrue(settings.enableSelectionTranslateHotkey)
        XCTAssertEqual(settings.selectionTranslateShortcutText, "option+d")
        XCTAssertEqual(settings.searchSelectionShortcutText, "option+g")
        XCTAssertFalse(settings.enableHoverTranslateHotkey)
        XCTAssertEqual(settings.hoverTranslateShortcutText, "option+h")
        XCTAssertEqual(settings.translationPanelAutoHideSeconds, 0)
        XCTAssertFalse(settings.showOnlyTranslation)
        XCTAssertTrue(settings.autoDetectLanguage)
        XCTAssertFalse(settings.offlineTranslationEnabled)
    }

    func testSaveAndLoadValues() {
        store.save("Custom Engine", for: TranslationSettingsStore.Key.activeEngineName)
        store.save(Language.chinese.rawValue, for: TranslationSettingsStore.Key.sourceLanguage)
        store.save(Language.english.rawValue, for: TranslationSettingsStore.Key.targetLanguage)
        store.save(false, for: TranslationSettingsStore.Key.enableClipboardHistory)
        store.save(250.0, for: TranslationSettingsStore.Key.clipboardHistoryLimit)
        store.save("cmd+shift+t", for: TranslationSettingsStore.Key.selectionTranslateShortcutText)
        store.save(true, for: TranslationSettingsStore.Key.showOnlyTranslation)
        store.saveYoudaoAppId("custom_app_id")
        store.saveYoudaoAppKey("custom_app_key")

        let reloaded = store.load()
        XCTAssertEqual(reloaded.activeEngineName, "Custom Engine")
        XCTAssertEqual(reloaded.sourceLanguage, .chinese)
        XCTAssertEqual(reloaded.targetLanguage, .english)
        XCTAssertFalse(reloaded.enableClipboardHistory)
        XCTAssertEqual(reloaded.clipboardHistoryLimit, 250.0)
        XCTAssertEqual(reloaded.selectionTranslateShortcutText, "cmd+shift+t")
        XCTAssertTrue(reloaded.showOnlyTranslation)
        XCTAssertEqual(reloaded.youdaoAppId, "custom_app_id")
        XCTAssertEqual(reloaded.youdaoAppKey, "custom_app_key")
    }

    func testLegacyCredentialsMigrationAndNoResurrectionOnClear() {
        // Seed legacy credentials into UserDefaults
        defaults.set("legacy_app_id", forKey: TranslationSettingsStore.Key.youdaoAppId)
        defaults.set("legacy_app_key", forKey: TranslationSettingsStore.Key.youdaoAppKey)

        // Load initially sees legacy keys
        let initialSettings = store.load()
        XCTAssertEqual(initialSettings.youdaoAppId, "legacy_app_id")
        XCTAssertEqual(initialSettings.youdaoAppKey, "legacy_app_key")

        // Perform migration
        store.migrateLegacyYoudaoCredentials(appId: initialSettings.youdaoAppId, appKey: initialSettings.youdaoAppKey)

        // Legacy keys must be removed from UserDefaults
        XCTAssertNil(defaults.string(forKey: TranslationSettingsStore.Key.youdaoAppId))
        XCTAssertNil(defaults.string(forKey: TranslationSettingsStore.Key.youdaoAppKey))

        // Credential store now holds them
        XCTAssertEqual(credentialStore.string(for: .youdaoAppId), "legacy_app_id")
        XCTAssertEqual(credentialStore.string(for: .youdaoAppKey), "legacy_app_key")

        // User clears credentials
        store.saveYoudaoAppId("")
        store.saveYoudaoAppKey("")

        // Credentials in Keychain are cleared
        XCTAssertNil(credentialStore.string(for: .youdaoAppId))
        XCTAssertNil(credentialStore.string(for: .youdaoAppKey))

        // Reloading settings must NOT resurrect legacy keys
        let afterClearSettings = store.load()
        XCTAssertEqual(afterClearSettings.youdaoAppId, "")
        XCTAssertEqual(afterClearSettings.youdaoAppKey, "")
        XCTAssertNil(defaults.string(forKey: TranslationSettingsStore.Key.youdaoAppId))
        XCTAssertNil(defaults.string(forKey: TranslationSettingsStore.Key.youdaoAppKey))
    }
}
