import AppKit
import AppzFoundation
import AppzHotKey
import AppzUI
import SwiftUI

// MARK: - Card khởi động, thuật ngữ & quyền

// Tách khỏi DictationSettingsView.swift cho gọn (giới hạn độ dài type body), dùng chung state của DictationSettingsView.

extension DictationSettingsView {
    // MARK: Thuật ngữ

    var vocabularySection: some View {
        AppzSettingsCard(title: L10n.string("dictation.vocabulary.title"), icon: "textformat") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                Text(L10n.string("dictation.vocabulary.help"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $vocabularyText)
                    .font(.system(.callout, design: .monospaced))
                    .frame(height: DictationMetrics.vocabularyEditorHeight)
                    .overlay(
                        RoundedRectangle(cornerRadius: DictationMetrics.vocabularyBorderCornerRadius)
                            .strokeBorder(.quaternary)
                    )
                    .accessibilityLabel(L10n.string("dictation.vocabulary.editorAccessibilityLabel"))
                    .accessibilityHint(L10n.string("dictation.vocabulary.editorAccessibilityHint"))
                HStack {
                    SettingsNoticeArea(notice: $vocabularyNotice)
                    Spacer()
                    Button(L10n.string("dictation.vocabulary.saveButton")) { saveVocabulary() }
                        .controlSize(.small)
                        .accessibilityLabel(L10n.string("dictation.vocabulary.saveAccessibilityLabel"))
                }
            }
        }
    }

    func saveVocabulary() {
        let items = vocabularyText
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        preferences.vocabulary = items
        if items.count > DictationAppContext.maxVocabularyCount {
            vocabularyNotice = SettingsNotice(
                "Đã lưu \(items.count) từ (Gemini lấy tối đa \(DictationAppContext.maxVocabularyCount) từ, Groq lấy trong ~900 ký tự).",
                style: .failure
            )
        } else {
            vocabularyNotice = SettingsNotice(L10n.format("dictation.vocabulary.savedFormat", items.count))
        }
    }

    // MARK: Sửa phiên âm & câu gần nhất

    var replacementsSection: some View {
        AppzSettingsCard(title: L10n.string("dictation.replacements.title"), icon: "arrow.left.arrow.right") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                Text(L10n.string("dictation.replacements.help"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $replacementsText)
                    .font(.system(.callout, design: .monospaced))
                    .frame(height: DictationMetrics.vocabularyEditorHeight)
                    .overlay(
                        RoundedRectangle(cornerRadius: DictationMetrics.vocabularyBorderCornerRadius)
                            .strokeBorder(.quaternary)
                    )
                    .accessibilityLabel(L10n.string("dictation.replacements.editorAccessibilityLabel"))
                Text(L10n.string("dictation.replacements.appHelp"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $appReplacementsText)
                    .font(.system(.callout, design: .monospaced))
                    .frame(height: DictationMetrics.vocabularyEditorHeight)
                    .overlay(
                        RoundedRectangle(cornerRadius: DictationMetrics.vocabularyBorderCornerRadius)
                            .strokeBorder(.quaternary)
                    )
                    .accessibilityLabel(L10n.string("dictation.replacements.appEditorAccessibilityLabel"))
                HStack {
                    SettingsNoticeArea(notice: $replacementsNotice)
                    Spacer()
                    Button(L10n.string("dictation.replacements.saveButton")) { saveReplacements() }
                        .controlSize(.small)
                        .accessibilityLabel(L10n.string("dictation.replacements.saveAccessibilityLabel"))
                }
            }
        }
    }

    func saveReplacements() {
        let global = ReplacementRules.parseGlobal(replacementsText)
        let perApp = ReplacementRules.parsePerApp(appReplacementsText)
        preferences.replacements = global
        preferences.appReplacements = perApp
        replacementsText = ReplacementRules.serializeGlobal(global)
        appReplacementsText = ReplacementRules.serializePerApp(perApp)
        let total = global.count + perApp.values.reduce(0) { $0 + $1.count }
        replacementsNotice = SettingsNotice(L10n.format("dictation.replacements.savedFormat", total))
    }

    var recentSection: some View {
        AppzSettingsCard(title: L10n.string("dictation.recent.title"), icon: "clock.arrow.circlepath") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                if preferences.recentTranscripts.isEmpty {
                    Text(L10n.string("dictation.recent.empty"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(preferences.recentTranscripts.enumerated()), id: \.offset) { _, text in
                        HStack(alignment: .firstTextBaseline, spacing: AppzSettingsMetrics.rowSpacing) {
                            Text(text)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button(L10n.string("dictation.recent.copyButton")) { copyRecent(text) }
                                .controlSize(.small)
                                .frame(minHeight: 24)
                                .accessibilityLabel(L10n.format("dictation.recent.copyAccessibilityFormat", text))
                        }
                    }
                    HStack {
                        Spacer()
                        Button(L10n.string("action.clear")) { preferences.clearRecentTranscripts() }
                            .controlSize(.small)
                            .frame(minHeight: 24)
                            .accessibilityLabel(L10n.string("dictation.recent.clearAccessibilityLabel"))
                    }
                }
            }
        }
    }

    func copyRecent(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Xung đột phím tắt

    var conflictsSection: some View {
        AppzSettingsCard(title: L10n.string("dictation.conflicts.title"), icon: "exclamationmark.triangle") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                if hotKeyCoordinator.conflicts.isEmpty {
                    Text(L10n.string("dictation.conflicts.empty"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(hotKeyCoordinator.conflicts) { conflict in
                        Label(
                            L10n.format(
                                "dictation.conflicts.rowFormat",
                                Self.hotkeyDisplayName(conflict.candidateName),
                                conflict.shortcutDisplay,
                                Self.hotkeyDisplayName(conflict.conflictingName)
                            ),
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: AppzSettingsMetrics.rowSpacing) {
                    Text(L10n.string("dictation.conflicts.resetHelp"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.string("dictation.conflicts.resetButton")) { resetDictationDefaults() }
                        .controlSize(.small)
                        .frame(minHeight: 24)
                        .accessibilityLabel(L10n.string("dictation.conflicts.resetAccessibilityLabel"))
                }
            }
        }
    }

    /// Tên candidate nội bộ ("translate", "Clipz capture"...) chỉ cần viết hoa chữ đầu cho dễ đọc.
    static func hotkeyDisplayName(_ name: String) -> String {
        name.prefix(1).uppercased() + name.dropFirst()
    }

    // MARK: Quyền

    /// Mọi quyền nằm duy nhất ở cửa sổ quyền thống nhất (`PermissionManager` gồm cả
    /// Microphone + Speech Recognition) — card này chỉ là lối vào, không lặp lại trạng thái.
    var permissionSection: some View {
        AppzSettingsCard(title: L10n.string("dictation.permission.title"), icon: "lock.shield") {
            HStack {
                Text(L10n.string("dictation.permission.unifiedNote"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(L10n.string("dictation.permission.unifiedButton")) {
                    PermissionWindowController.shared.show()
                }
                .controlSize(.small)
                .accessibilityLabel(L10n.string("dictation.permission.unifiedAccessibilityLabel"))
            }
        }
    }

    func refreshPermissions() {
        permissions.refresh()
    }

    // MARK: Model & trạng thái Apple

    /// Model Gemini Live cho dictation: lưu khi bấm Lưu hoặc nhấn Enter, field rỗng bị bỏ qua.
    func geminiModelRow() -> some View {
        let trimmed = geminiModelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return AppzSettingsRow(title: L10n.string("dictation.model.title")) {
            HStack(spacing: AppzSettingsMetrics.rowSpacing) {
                TextField(L10n.string("dictation.model.placeholder"), text: $geminiModelDraft)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.callout, design: .monospaced))
                    .accessibilityLabel(L10n.string("dictation.model.title"))
                    .onSubmit { saveGeminiModel() }
                Button(L10n.string("dictation.apiKey.saveButton")) { saveGeminiModel() }
                    .controlSize(.small)
                    .disabled(trimmed.isEmpty || trimmed == preferences.geminiModel)
                    .accessibilityLabel(L10n.string("dictation.model.saveAccessibilityLabel"))
            }
        }
    }

    func saveGeminiModel() {
        let trimmed = geminiModelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        preferences.geminiModel = trimmed
        geminiModelDraft = trimmed
    }

    /// Trạng thái on-device của Apple theo ngôn ngữ đang chọn; gọi lại khi đổi ngôn ngữ.
    func refreshAppleStatus() {
        let locale = preferences.dictationLanguage.appleLocale ?? AppleSpeechEngine.defaultLocale
        appleOnDeviceSupported = AppleSpeechEngine.supportsOnDevice(locale: locale)
    }

    /// Đặt lại tuỳ chọn dictation về mặc định và đồng bộ các editor đang mở.
    func resetDictationDefaults() {
        preferences.resetToDefaults()
        shortcutDraft = preferences.hotkey
        geminiModelDraft = preferences.geminiModel
        refreshAppleStatus()
    }
}
