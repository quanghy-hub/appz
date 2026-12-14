import AppzTranslation
import Foundation

struct TranslationManagerSettings {
    var activeEngineName: String
    /// Stable identifier migrated from `activeEngineName` on load; preferred for routing.
    var activeEngineIdentifier: TranslationEngineIdentifier? = nil
    var sourceLanguage: Language
    var targetLanguage: Language
    var youdaoAppId: String
    var youdaoAppKey: String
    var enableClipboardHistory: Bool
    var enableTextFieldPill: Bool = true
    var clipboardHistoryLimit: Double
    var clipzShortcutText: String
    var clipzCaptureShortcutText: String
    var clipzWindowCaptureShortcutText: String
    var clipzOCRShortcutText: String
    var uiDebugCaptureShortcutText: String
    var uiDebugWindowCaptureShortcutText: String
    var clipzFontSize: Double
    var enableSelectionTranslateHotkey: Bool
    var selectionTranslateShortcutText: String
    var searchSelectionShortcutText: String
    var enableHoverTranslateHotkey: Bool
    var hoverTranslateShortcutText: String
    var translationPanelAutoHideSeconds: Double
    var showOnlyTranslation: Bool
    var autoDetectLanguage: Bool
    var offlineTranslationEnabled: Bool
    var ignoreConcealedClipboardItems: Bool
}
