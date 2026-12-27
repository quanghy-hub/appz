import AppzHotKey
import AppzTranslation
import Combine
import Foundation

@MainActor
public class AppSettings: ObservableObject {
    private let settingsStore: TranslationSettingsStore
    private let launchAtLoginController: LaunchAtLoginControlling

    @Published private(set) var launchAtLogin: Bool = false
    @Published var launchAtLoginError: String?

    @Published var enableClipboardHistory: Bool {
        didSet { settingsStore.save(enableClipboardHistory, for: TranslationSettingsStore.Key.enableClipboardHistory) }
    }

    @Published var enableTextFieldPill: Bool {
        didSet { settingsStore.save(enableTextFieldPill, for: TranslationSettingsStore.Key.enableTextFieldPill) }
    }

    @Published var textFieldPillBlockedBundleIDs: [String] {
        didSet { settingsStore.save(textFieldPillBlockedBundleIDs, for: TranslationSettingsStore.Key.textFieldPillBlockedBundleIDs) }
    }

    @Published var ignoreConcealedClipboardItems: Bool {
        didSet { settingsStore.save(ignoreConcealedClipboardItems, for: TranslationSettingsStore.Key.ignoreConcealedClipboardItems) }
    }

    @Published var clipboardHistoryLimit: Double {
        didSet { settingsStore.save(clipboardHistoryLimit, for: TranslationSettingsStore.Key.clipboardHistoryLimit) }
    }

    @Published var clipzShortcutText: String {
        didSet { settingsStore.save(clipzShortcutText, for: TranslationSettingsStore.Key.clipzShortcutText) }
    }

    @Published var clipzCaptureShortcutText: String {
        didSet { settingsStore.save(clipzCaptureShortcutText, for: TranslationSettingsStore.Key.clipzCaptureShortcutText) }
    }

    @Published var clipzWindowCaptureShortcutText: String {
        didSet { settingsStore.save(clipzWindowCaptureShortcutText, for: TranslationSettingsStore.Key.clipzWindowCaptureShortcutText) }
    }

    @Published var clipzOCRShortcutText: String {
        didSet { settingsStore.save(clipzOCRShortcutText, for: TranslationSettingsStore.Key.clipzOCRShortcutText) }
    }

    @Published var uiDebugCaptureShortcutText: String {
        didSet { settingsStore.save(uiDebugCaptureShortcutText, for: TranslationSettingsStore.Key.uiDebugCaptureShortcutText) }
    }

    @Published var uiDebugWindowCaptureShortcutText: String {
        didSet { settingsStore.save(uiDebugWindowCaptureShortcutText, for: TranslationSettingsStore.Key.uiDebugWindowCaptureShortcutText) }
    }

    @Published var clipzFontSize: Double {
        didSet { settingsStore.save(clipzFontSize, for: TranslationSettingsStore.Key.clipzFontSize) }
    }

    @Published var enableSelectionTranslateHotkey: Bool {
        didSet { settingsStore.save(enableSelectionTranslateHotkey, for: TranslationSettingsStore.Key.enableSelectionTranslateHotkey) }
    }

    @Published var selectionTranslateShortcutText: String {
        didSet { settingsStore.save(selectionTranslateShortcutText, for: TranslationSettingsStore.Key.selectionTranslateShortcutText) }
    }

    @Published var searchSelectionShortcutText: String {
        didSet { settingsStore.save(searchSelectionShortcutText, for: TranslationSettingsStore.Key.searchSelectionShortcutText) }
    }

    @Published var enableHoverTranslateHotkey: Bool {
        didSet { settingsStore.save(enableHoverTranslateHotkey, for: TranslationSettingsStore.Key.enableHoverTranslateHotkey) }
    }

    @Published var hoverTranslateShortcutText: String {
        didSet { settingsStore.save(hoverTranslateShortcutText, for: TranslationSettingsStore.Key.hoverTranslateShortcutText) }
    }

    @Published var translationPanelAutoHideSeconds: Double {
        didSet { settingsStore.save(translationPanelAutoHideSeconds, for: TranslationSettingsStore.Key.translationPanelAutoHideSeconds) }
    }

    @Published var showOnlyTranslation: Bool {
        didSet { settingsStore.save(showOnlyTranslation, for: TranslationSettingsStore.Key.showOnlyTranslation) }
    }

    public convenience init() {
        self.init(
            defaults: RuntimeEnvironment.defaultUserDefaults,
            credentialStore: .shared,
            launchAtLogin: LaunchAtLoginController()
        )
    }

    public init(
        defaults: UserDefaults = RuntimeEnvironment.defaultUserDefaults,
        credentialStore: TranslationCredentialStore = .shared,
        launchAtLogin: LaunchAtLoginControlling = LaunchAtLoginController()
    ) {
        let store = TranslationSettingsStore(defaults: defaults, credentialStore: credentialStore)
        settingsStore = store
        launchAtLoginController = launchAtLogin

        let settings = store.load()
        self.launchAtLogin = launchAtLogin.isEnabled
        enableClipboardHistory = settings.enableClipboardHistory
        enableTextFieldPill = settings.enableTextFieldPill
        textFieldPillBlockedBundleIDs = settings.textFieldPillBlockedBundleIDs
        ignoreConcealedClipboardItems = settings.ignoreConcealedClipboardItems
        clipboardHistoryLimit = settings.clipboardHistoryLimit
        clipzShortcutText = settings.clipzShortcutText
        clipzCaptureShortcutText = settings.clipzCaptureShortcutText
        clipzWindowCaptureShortcutText = settings.clipzWindowCaptureShortcutText
        clipzOCRShortcutText = settings.clipzOCRShortcutText
        uiDebugCaptureShortcutText = settings.uiDebugCaptureShortcutText
        uiDebugWindowCaptureShortcutText = settings.uiDebugWindowCaptureShortcutText
        clipzFontSize = settings.clipzFontSize
        enableSelectionTranslateHotkey = settings.enableSelectionTranslateHotkey
        selectionTranslateShortcutText = settings.selectionTranslateShortcutText
        searchSelectionShortcutText = settings.searchSelectionShortcutText
        enableHoverTranslateHotkey = settings.enableHoverTranslateHotkey
        hoverTranslateShortcutText = settings.hoverTranslateShortcutText
        translationPanelAutoHideSeconds = settings.translationPanelAutoHideSeconds
        showOnlyTranslation = settings.showOnlyTranslation
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        guard launchAtLogin != enabled else { return }
        do {
            try launchAtLoginController.setEnabled(enabled)
            launchAtLogin = launchAtLoginController.isEnabled
            launchAtLoginError = nil
        } catch {
            launchAtLogin = launchAtLoginController.isEnabled
            launchAtLoginError = error.localizedDescription
        }
    }

    public func refreshLaunchAtLogin() {
        let current = launchAtLoginController.isEnabled
        if launchAtLogin != current {
            launchAtLogin = current
        }
    }

    public var selectionTranslateShortcut: AppzShortcut? {
        AppzShortcut.parseGlobalHotKey(selectionTranslateShortcutText)
    }

    public var searchSelectionShortcut: AppzShortcut? {
        AppzShortcut.parseGlobalHotKey(searchSelectionShortcutText)
    }

    public var hoverTranslateShortcut: AppzShortcut? {
        AppzShortcut.parseGlobalHotKey(hoverTranslateShortcutText)
    }

    public var clipzShortcut: AppzShortcut? {
        AppzShortcut.parseGlobalHotKey(clipzShortcutText)
    }

    public var clipzCaptureShortcut: AppzShortcut? {
        AppzShortcut.parseGlobalHotKey(clipzCaptureShortcutText)
    }

    public var clipzWindowCaptureShortcut: AppzShortcut? {
        AppzShortcut.parseGlobalHotKey(clipzWindowCaptureShortcutText)
    }

    public var clipzOCRShortcut: AppzShortcut? {
        AppzShortcut.parseGlobalHotKey(clipzOCRShortcutText)
    }

    public var uiDebugCaptureShortcut: AppzShortcut? {
        AppzShortcut.parseGlobalHotKey(uiDebugCaptureShortcutText)
    }

    public var uiDebugWindowCaptureShortcut: AppzShortcut? {
        AppzShortcut.parseGlobalHotKey(uiDebugWindowCaptureShortcutText)
    }
}
