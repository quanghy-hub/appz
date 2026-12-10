import AppKit
import AppzFoundation
import AppzHotKey
import AppzHub
import AppzUI
import SwiftUI

/// Mục sidebar của scaffold dùng chung; mỗi mục hiện một card ở cột detail.
enum DictationSettingsSection: String, CaseIterable, Hashable {
    case shortcut
    case launch
    case engine
    case keys
    case vocabulary
    case permission
    case about

    var title: String {
        switch self {
        case .shortcut: "Phím tắt"
        case .launch: "Khởi động"
        case .engine: "Thứ tự engine"
        case .keys: "API key"
        case .vocabulary: "Thuật ngữ"
        case .permission: "Quyền"
        case .about: "Dùng & thông tin"
        }
    }

    var subtitle: String? {
        switch self {
        case .shortcut: "Cách kích hoạt"
        case .launch: "Mở khi đăng nhập"
        case .engine: "Ưu tiên xử lý"
        case .keys: "Keychain"
        case .vocabulary: "Từ tiếng Anh"
        case .permission: "Hệ thống"
        case .about: "Cách dùng & phiên bản"
        }
    }

    var icon: String {
        switch self {
        case .shortcut: "keyboard"
        case .launch: "power"
        case .engine: "arrow.up.arrow.down"
        case .keys: "key"
        case .vocabulary: "textformat"
        case .permission: "lock.shield"
        case .about: "info.circle"
        }
    }
}

struct SettingsView: View {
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
    @State var launchAtLogin = LaunchAtLoginManager.isAppServiceEnabled
    @State var launchError: String?
    @State private var selectedSection: DictationSettingsSection? = .shortcut

    var body: some View {
        AppzSettingsSplitLayout {
            AppzSettingsSidebarList(items: DictationSettingsSection.allCases, selection: $selectedSection) { section in
                AppzSettingsSidebarRow(title: section.title, subtitle: section.subtitle, icon: section.icon)
            }
        } detail: {
            switch selectedSection ?? .shortcut {
            case .shortcut:
                triggerSection
            case .launch:
                launchSection
            case .engine:
                engineSection
            case .keys:
                keySection
            case .vocabulary:
                vocabularySection
            case .permission:
                permissionSection
            case .about:
                aboutSection
                appInfoSection
            }
        }
        .onAppear {
            loadKeys()
            vocabularyText = preferences.vocabulary.joined(separator: "\n")
            shortcutDraft = preferences.hotkey
            refreshPermissions()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermissions()
        }
    }

    // MARK: - Phím tắt

    private var triggerSection: some View {
        AppzSettingsCard(title: "Phím tắt", icon: "keyboard") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                AppzSettingsRow(title: "Phím") {
                    AppzShortcutRecorderField(shortcut: shortcutBinding)
                }

                Picker("Cách kích hoạt phím tắt", selection: $preferences.triggerMode) {
                    ForEach(TriggerMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Cách kích hoạt")
                .accessibilityValue(preferences.triggerMode.displayName)

                Text(preferences.triggerMode.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("Cần ít nhất một phím bổ trợ (Cmd/Option/Control/Shift). Bấm Delete để bỏ gán.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let invalidShortcut {
                    Label(
                        "Tổ hợp \(invalidShortcut.displayString) thiếu phím bổ trợ nên macOS không đăng ký được. "
                            + "Thêm Cmd/Option/Control/Shift.",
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
        AppzSettingsCard(title: "API key (lưu trong Keychain)", icon: "key") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                keyRow(title: "Gemini", text: $geminiKey, kind: .gemini)
                keyRow(title: "Groq", text: $groqKey, kind: .groq)
                Text("Cả hai đều có free tier. Gemini free có thể bị Google dùng dữ liệu để cải thiện sản phẩm.")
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
            Button("Xoá key", role: .destructive) { deletePendingKey() }
            Button("Giữ lại", role: .cancel) { pendingDeleteKey = nil }
        } message: { kind in
            Text("Key \(Self.title(for: kind)) sẽ bị xoá khỏi Keychain. Engine cần key này sẽ không chạy được nữa.")
        }
    }

    private var deleteKeyTitle: String {
        guard let pendingDeleteKey else { return "Xoá API key?" }
        return "Xoá key \(Self.title(for: pendingDeleteKey))?"
    }

    /// Một dòng key: Lưu (chỉ bật khi field khác Keychain) tách hẳn khỏi Xoá (có xác nhận).
    private func keyRow(title: String, text: Binding<String>, kind: EngineKind) -> some View {
        let stored = storedKeys[kind] ?? ""
        let trimmed = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return AppzSettingsRow(title: title) {
            HStack(spacing: AppzSettingsMetrics.rowSpacing) {
                SecureField("dán key vào đây", text: text)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.callout, design: .monospaced))
                    .accessibilityLabel("API key \(title)")
                Button("Lưu") { saveKey(text: text, title: title, kind: kind) }
                    .controlSize(.small)
                    .disabled(trimmed.isEmpty || trimmed == stored)
                    .help(trimmed == stored ? "Key chưa thay đổi" : "Lưu key \(title) vào Keychain")
                    .accessibilityLabel("Lưu API key \(title)")
                Button("Xoá") { pendingDeleteKey = kind }
                    .controlSize(.small)
                    .disabled(stored.isEmpty)
                    .help(stored.isEmpty ? "Chưa có key \(title) để xoá" : "Xoá key \(title) khỏi Keychain")
                    .accessibilityLabel("Xoá API key \(title)")
            }
        }
    }

    /// Chỉ lưu key mới; field rỗng không bao giờ xoá key đã có.
    private func saveKey(text: Binding<String>, title: String, kind: EngineKind) {
        let trimmed = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard KeychainStore.save(trimmed, for: KeychainStore.account(for: kind)) else {
            keyNotice = SettingsNotice("Không lưu được key \(title) — thử lại", style: .failure)
            return
        }
        storedKeys[kind] = trimmed
        text.wrappedValue = trimmed
        keyNotice = SettingsNotice("Đã lưu key \(title)")
    }

    /// Xoá key đã được user xác nhận trong hộp thoại.
    private func deletePendingKey() {
        guard let kind = pendingDeleteKey else { return }
        pendingDeleteKey = nil
        let title = Self.title(for: kind)
        guard KeychainStore.delete(KeychainStore.account(for: kind)) else {
            keyNotice = SettingsNotice("Không xoá được key \(title)", style: .failure)
            return
        }
        storedKeys[kind] = ""
        clearKeyField(for: kind)
        keyNotice = SettingsNotice("Đã xoá key \(title)")
    }

    private func clearKeyField(for kind: EngineKind) {
        switch kind {
        case .gemini: geminiKey = ""
        case .groq: groqKey = ""
        case .apple: break
        }
    }

    private func loadKeys() {
        var keys = storedKeys
        for kind in EngineKind.allCases where kind.requiresAPIKey {
            keys[kind] = KeychainStore.read(KeychainStore.account(for: kind)) ?? ""
        }
        storedKeys = keys
        geminiKey = keys[.gemini] ?? ""
        groqKey = keys[.groq] ?? ""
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
        AppzSettingsCard(title: "Dùng", icon: "mic") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing / 2) {
                Text(preferences.triggerMode == .toggle
                    ? "\(hotkeyLabel): bấm để bắt đầu · bấm lần nữa để dừng · Esc huỷ"
                    : "\(hotkeyLabel): giữ để nói · thả để chèn · Esc huỷ")
                Text("Chưa cấp Accessibility thì phím tắt sẽ không nhận.")
                Text("Bấm icon trên menu bar để bật/tắt mic thủ công.")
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
            tagPrefix: "dictation-z-"
        )
    }

    /// Tổ hợp đã gán, hoặc nhãn thay thế khi phím tắt đang tắt.
    private var hotkeyLabel: String {
        preferences.hotkey?.displayString ?? "chưa gán"
    }
}
