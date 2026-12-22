import AppKit
import AppzFoundation
import AppzHotKey
import AppzHub
import AppzUI
import SwiftUI

struct DictationSettingsView: View {
    @ObservedObject var preferences: DictationPreferences
    /// Coordinator quyền dùng chung (AppzPermissions), giữ sống suốt đời app.
    let permissions: DictationPermissions

    init(preferences: DictationPreferences, permissions: DictationPermissions) {
        _preferences = ObservedObject(wrappedValue: preferences)
        self.permissions = permissions
    }

    @State private var geminiKey = ""
    @State private var groqKey = ""
    /// Key đang thật sự nằm trong Keychain: dùng để biết field đã đổi hay chưa (Lưu chỉ bật khi có thay đổi).
    @State var storedKeys: [EngineKind: String] = [:]
    @State var vocabularyText = ""
    /// Tổ hợp user vừa ghi, kể cả tổ hợp sai: giữ lại để hiện cảnh báo thay vì nuốt mất.
    @State private var shortcutDraft: AppzShortcut?
    @State private var keyNotice: SettingsNotice?
    @State var vocabularyNotice: SettingsNotice?
    @State private var pendingDeleteKey: EngineKind?
    // Không `private`: card Khởi động và card Quyền nằm ở SettingsSections.swift.
    @State var accessibilityGranted = AppzShortcutMonitor.accessibilityGranted()
    @State var microphoneAccess = AudioRecorder.microphoneAuthorization()
    @State var speechAccess = DictationPermissionMapping.speechAccess()

    var body: some View {
        embeddedBody
    }

    func loadInitialData() {
        loadKeys()
        vocabularyText = preferences.vocabulary.joined(separator: "\n")
        shortcutDraft = preferences.hotkey
        refreshPermissions()
    }

    /// Bố cục nhúng trong tab Settings của TextZ: tách layout sidebar chỉ hợp với cửa sổ riêng,
    /// ở đây xếp chồng mọi section thành card dọc thay vì sidebar + detail.
    var embeddedBody: some View {
        VStack(alignment: .leading, spacing: AppzSettingsMetrics.sectionSpacing) {
            triggerSection
            engineSection
            keySection
            vocabularySection
            permissionSection
            aboutSection
            appInfoSection
        }
        .onAppear { loadInitialData() }
    }

    // MARK: - Phím tắt

    private var triggerSection: some View {
        AppzSettingsCard(title: L10n.string("dictation.shortcut.title"), icon: "keyboard") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                AppzSettingsRow(title: L10n.string("dictation.shortcut.keyTitle")) {
                    AppzShortcutRecorderField(shortcut: shortcutBinding)
                }

                Picker(L10n.string("dictation.shortcut.pickerLabel"), selection: $preferences.triggerMode) {
                    ForEach(TriggerMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel(L10n.string("dictation.shortcut.activationAccessibilityLabel"))
                .accessibilityValue(preferences.triggerMode.displayName)

                Text(preferences.triggerMode.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(L10n.string("dictation.shortcut.requireModifierHelp"))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let invalidShortcut {
                    Label(
                        L10n.format("dictation.shortcut.invalidFormat", invalidShortcut.displayString),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Recorder ghi vào bản nháp trước: tổ hợp sai được giữ lại để hiện cảnh báo
    /// (ghi thẳng vào `preferences` sẽ bị đổi thành `nil` và tắt luôn phím tắt đang dùng).
    private var shortcutBinding: Binding<AppzShortcut?> {
        Binding(get: { shortcutDraft ?? preferences.hotkey }, set: apply)
    }

    private var invalidShortcut: AppzShortcut? {
        guard let shortcutDraft, !shortcutDraft.isValidGlobalHotKey else { return nil }
        return shortcutDraft
    }

    private func apply(_ shortcut: AppzShortcut?) {
        shortcutDraft = shortcut
        guard shortcut == nil || shortcut?.isValidGlobalHotKey == true else { return }
        preferences.hotkey = shortcut
    }

    // MARK: - API key

    private var keySection: some View {
        AppzSettingsCard(title: L10n.string("dictation.apiKey.title"), icon: "key") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                keyRow(title: "Gemini", text: $geminiKey, kind: .gemini)
                keyRow(title: "Groq", text: $groqKey, kind: .groq)
                Text(L10n.string("dictation.apiKey.freeTierNote"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                SettingsNoticeArea(notice: $keyNotice)
            }
        }
        .confirmationDialog(
            deleteKeyTitle,
            isPresented: Binding(
                get: { pendingDeleteKey != nil },
                set: { isPresented in
                    if !isPresented {
                        pendingDeleteKey = nil
                    }
                }
            ),
            titleVisibility: .visible,
            presenting: pendingDeleteKey
        ) { _ in
            Button(L10n.string("dictation.apiKey.deleteButton"), role: .destructive) { deletePendingKey() }
            Button(L10n.string("dictation.apiKey.keepButton"), role: .cancel) { pendingDeleteKey = nil }
        } message: { kind in
            Text(L10n.format("dictation.apiKey.deleteMessageFormat", Self.title(for: kind)))
        }
    }

    private var deleteKeyTitle: String {
        guard let pendingDeleteKey else { return L10n.string("dictation.apiKey.deleteTitle") }
        return L10n.format("dictation.apiKey.deleteTitleFormat", Self.title(for: pendingDeleteKey))
    }

    /// Một dòng key: Lưu (chỉ bật khi field khác Keychain) tách hẳn khỏi Xoá (có xác nhận).
    private func keyRow(title: String, text: Binding<String>, kind: EngineKind) -> some View {
        let stored = storedKeys[kind] ?? ""
        let trimmed = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return AppzSettingsRow(title: title) {
            HStack(spacing: AppzSettingsMetrics.rowSpacing) {
                SecureField(L10n.string("dictation.apiKey.placeholder"), text: text)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.callout, design: .monospaced))
                    .accessibilityLabel(L10n.format("dictation.apiKey.keyFieldAccessibilityFormat", title))
                Button(L10n.string("dictation.apiKey.saveButton")) { saveKey(text: text, title: title, kind: kind) }
                    .controlSize(.small)
                    .disabled(trimmed.isEmpty || trimmed == stored)
                    .help(trimmed == stored ? L10n.string("dictation.apiKey.saveHelpUnchanged") : L10n.format("dictation.apiKey.saveHelpFormat", title))
                    .accessibilityLabel(L10n.format("dictation.apiKey.saveAccessibilityFormat", title))
                Button(L10n.string("dictation.apiKey.deleteButtonShort")) { pendingDeleteKey = kind }
                    .controlSize(.small)
                    .disabled(stored.isEmpty)
                    .help(stored.isEmpty ? L10n.format("dictation.apiKey.deleteHelpNoneFormat", title) : L10n.format(
                        "dictation.apiKey.deleteHelpFormat",
                        title
                    ))
                    .accessibilityLabel(L10n.format("dictation.apiKey.deleteAccessibilityFormat", title))
            }
        }
    }

    /// Chỉ lưu key mới; field rỗng không bao giờ xoá key đã có.
    private func saveKey(text: Binding<String>, title: String, kind: EngineKind) {
        let trimmed = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard KeychainStore.save(trimmed, for: KeychainStore.account(for: kind)) else {
            keyNotice = SettingsNotice(L10n.format("dictation.apiKey.saveFailedFormat", title), style: .failure)
            return
        }
        storedKeys[kind] = trimmed
        text.wrappedValue = trimmed
        keyNotice = SettingsNotice(L10n.format("dictation.apiKey.savedFormat", title))
    }

    /// Xoá key đã được user xác nhận trong hộp thoại.
    private func deletePendingKey() {
        guard let kind = pendingDeleteKey else { return }
        pendingDeleteKey = nil
        let title = Self.title(for: kind)
        guard KeychainStore.delete(KeychainStore.account(for: kind)) else {
            keyNotice = SettingsNotice(L10n.format("dictation.apiKey.deleteFailedFormat", title), style: .failure)
            return
        }
        storedKeys[kind] = ""
        clearKeyField(for: kind)
        keyNotice = SettingsNotice(L10n.format("dictation.apiKey.deletedFormat", title))
    }

    private func clearKeyField(for kind: EngineKind) {
        switch kind {
        case .gemini: geminiKey = ""
        case .groq: groqKey = ""
        case .apple: break
        }
    }

    func loadKeys() {
        var keys = storedKeys
        for kind in EngineKind.allCases where kind.requiresAPIKey {
            keys[kind] = KeychainStore.read(KeychainStore.account(for: kind)) ?? ""
        }
        storedKeys = keys
        geminiKey = keys[.gemini] ?? ""
        groqKey = keys[.groq] ?? ""
        DebugLog.write("[settings] loadKeys geminiKey=\(!(keys[.gemini] ?? "").isEmpty) groqKey=\(!(keys[.groq] ?? "").isEmpty)")
    }

    static func title(for kind: EngineKind) -> String {
        switch kind {
        case .gemini: "Gemini"
        case .groq: "Groq"
        case .apple: "Apple"
        }
    }

    // MARK: - Dùng & thông tin

    private var aboutSection: some View {
        AppzSettingsCard(title: L10n.string("dictation.about.title"), icon: "mic") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing / 2) {
                Text(
                    preferences.triggerMode == .toggle
                        ? L10n.format("dictation.about.toggleFormat", hotkeyLabel)
                        : L10n.format("dictation.about.holdFormat", hotkeyLabel)
                )
                Text(L10n.string("dictation.about.accessibilityNote"))
                Text(L10n.string("dictation.about.menuBarNote"))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var appInfoSection: some View {
        AppzAboutCard(
            metadata: AppMetadata.current(),
            owner: "quanghy-hub",
            repo: "appz",
            tagPrefix: "textz-"
        )
    }

    /// Tổ hợp đã gán, hoặc nhãn thay thế khi phím tắt đang tắt.
    private var hotkeyLabel: String {
        preferences.hotkey?.displayString ?? L10n.string("dictation.shortcut.unassigned")
    }
}
