import AppKit
import AppzFoundation
import AppzHotKey
import AppzHub
import AppzUI
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: DictationPreferences
    @State private var geminiKey = KeychainStore.read(KeychainStore.account(for: .gemini)) ?? ""
    @State private var groqKey = KeychainStore.read(KeychainStore.account(for: .groq)) ?? ""
    @State private var vocabularyText = ""
    @State private var savedNotice: String?
    @State private var accessibilityGranted = AppzShortcutMonitor.accessibilityGranted()
    @State private var microphoneAccess = AudioRecorder.microphoneAuthorization()
    @State private var speechAccess = PermissionGate.speechAccess()
    @State private var launchAtLogin = LaunchAtLoginManager.isAppServiceEnabled
    @State private var launchError: String?

    private let gate = PermissionGate()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                triggerSection
                launchSection
                engineSection
                keySection
                vocabularySection
                permissionSection
                aboutSection
                appInfoSection
            }
            .padding(18)
        }
        .frame(width: 560, height: 640)
        .onAppear {
            vocabularyText = preferences.vocabulary.joined(separator: "\n")
            refreshPermissions()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermissions()
        }
    }

    private var triggerSection: some View {
        AppzSettingsCard(title: "Phím tắt", icon: "keyboard") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Phím").font(.system(size: 12))
                    Spacer()
                    AppzShortcutRecorderField(shortcut: $preferences.hotkey)
                }

                Picker("", selection: $preferences.triggerMode) {
                    ForEach(TriggerMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Text(preferences.triggerMode.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Text("Cần ít nhất một phím bổ trợ (Cmd/Option/Control/Shift). Bấm Delete để bỏ gán.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                if let shortcut = preferences.hotkey, !shortcut.isValidGlobalHotKey {
                    Text("Tổ hợp thiếu phím bổ trợ nên macOS không đăng ký được. Thêm Cmd/Option/Control/Shift.")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private var engineSection: some View {
        AppzSettingsCard(title: "Thứ tự engine", icon: "arrow.up.arrow.down") {
            VStack(spacing: 8) {
                ForEach(Array(preferences.engineOrder.enumerated()), id: \.element) { index, kind in
                    HStack(spacing: 10) {
                        Text("\(index + 1)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(kind.displayName).font(.system(size: 13, weight: .medium))
                                if kind.requiresAPIKey {
                                    Circle()
                                        .fill(KeychainStore.hasKey(kind) ? Color.green : Color.orange)
                                        .frame(width: 6, height: 6)
                                }
                            }
                            Text(kind.detail)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { preferences.move(kind, by: -1) } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.borderless)
                            .disabled(index == 0)
                        Button { preferences.move(kind, by: 1) } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.borderless)
                            .disabled(index == preferences.engineOrder.count - 1)
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 8)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                }

                HStack {
                    Toggle("Tự chuyển engine khi lỗi hoặc quá tải", isOn: $preferences.autoFallback)
                        .toggleStyle(.checkbox)
                    Spacer()
                    Button("Mặc định") { preferences.resetOrder() }
                        .controlSize(.small)
                }
                .padding(.top, 4)
            }
        }
    }

    private var keySection: some View {
        AppzSettingsCard(title: "API key (lưu trong Keychain)", icon: "key") {
            VStack(alignment: .leading, spacing: 10) {
                keyRow(title: "Gemini", text: $geminiKey, kind: .gemini)
                keyRow(title: "Groq", text: $groqKey, kind: .groq)
                Text("Cả hai đều có free tier. Gemini free có thể bị Google dùng dữ liệu để cải thiện sản phẩm.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                if let savedNotice {
                    Text(savedNotice).font(.system(size: 11)).foregroundStyle(.green)
                }
            }
        }
    }

    private func keyRow(title: String, text: Binding<String>, kind: EngineKind) -> some View {
        HStack(spacing: 8) {
            Text(title).frame(width: 56, alignment: .leading).font(.system(size: 12))
            SecureField("dán key vào đây", text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
            Button("Lưu") {
                let trimmed = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    let removed = KeychainStore.delete(KeychainStore.account(for: kind))
                    savedNotice = removed ? "Đã xoá key \(title)" : "Không xoá được key \(title)"
                } else {
                    let saved = KeychainStore.save(trimmed, for: KeychainStore.account(for: kind))
                    savedNotice = saved ? "Đã lưu key \(title)" : "Không lưu được key \(title) — thử lại"
                }
            }
            .controlSize(.small)
        }
    }

    private var vocabularySection: some View {
        AppzSettingsCard(title: "Thuật ngữ tiếng Anh", icon: "textformat") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Mỗi dòng một từ. Gemini dùng làm custom vocabulary, Groq dùng làm prompt.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextEditor(text: $vocabularyText)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(height: 110)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                HStack {
                    Spacer()
                    Button("Lưu thuật ngữ") {
                        preferences.vocabulary = vocabularyText
                            .split(whereSeparator: \.isNewline)
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty }
                        savedNotice = "Đã lưu \(preferences.vocabulary.count) thuật ngữ"
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private var aboutSection: some View {
        AppzSettingsCard(title: "Dùng", icon: "mic") {
            VStack(alignment: .leading, spacing: 4) {
                Text(preferences.triggerMode == .toggle
                    ? "\(hotkeyLabel): bấm để bắt đầu · bấm lần nữa để dừng · Esc huỷ"
                    : "\(hotkeyLabel): giữ để nói · thả để chèn · Esc huỷ")
                Text("Chưa cấp Accessibility thì phím tắt sẽ không nhận.")
                Text("Bấm icon trên menu bar để bật/tắt mic thủ công.")
                Text("Đổi thứ tự engine: kéo Groq lên đầu nếu Gemini bị 429.")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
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

// MARK: - Khởi động cùng máy & quyền

/// Tách khỏi thân struct cho gon (giới hạn độ dài type body).
private extension SettingsView {
    var launchSection: some View {
        AppzSettingsCard(title: "Khởi động", icon: "power") {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Mở Dictation-Z khi đăng nhập", isOn: Binding(
                    get: { launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                ))
                .toggleStyle(.checkbox)

                Text("Bật để phím tắt sẵn sàng ngay sau khi đăng nhập macOS.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                if let launchError {
                    Text(launchError)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Mở Login Items") {
                        Task { @MainActor in LaunchAtLoginManager.shared.openSystemLoginItemsSettings() }
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    /// Bật/tắt login item và báo lỗi thật (kể cả khi macOS chưa duyệt login item).
    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLoginManager.setAppServiceEnabled(enabled)
            launchError = enabled && !LaunchAtLoginManager.isAppServiceEnabled
                ? "macOS chưa duyệt login item. Bật trong System Settings › General › Login Items."
                : nil
        } catch {
            DebugLog.write("launch at login failed enabled=\(enabled): \(error.localizedDescription)")
            launchError = enabled
                ? "Không bật được khởi động cùng máy. Thử lại hoặc bật trong Login Items."
                : "Không tắt được khởi động cùng máy. Thử lại hoặc tắt trong Login Items."
        }
        launchAtLogin = LaunchAtLoginManager.isAppServiceEnabled
    }

    var permissionSection: some View {
        AppzSettingsCard(title: "Quyền", icon: "lock.shield") {
            VStack(alignment: .leading, spacing: 8) {
                permissionRow(title: "Accessibility", state: accessibilityState) {
                    gate.openAccessibilitySettings()
                    refreshPermissions()
                }
                Text("Cần Accessibility để bắt phím tắt toàn hệ thống và dán ⌘V.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                permissionRow(title: "Microphone", state: microphoneState) {
                    gate.openMicrophoneSettings()
                    refreshPermissions()
                }
                permissionRow(title: "Speech Recognition", state: speechState) {
                    gate.openSpeechSettings()
                    refreshPermissions()
                }
                if speechState == .denied {
                    Text("Speech Recognition bị từ chối nên engine Apple không chạy được. "
                        + "Bật lại trong System Settings › Privacy & Security › Speech Recognition.")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Button("Mở Microphone") { gate.openMicrophoneSettings() }
                    Button("Mở Speech Recognition") { gate.openSpeechSettings() }
                    Button("Kiểm tra lại") { refreshPermissions() }
                }
                .controlSize(.small)
            }
        }
    }

    private func permissionRow(title: String, state: PermissionState, action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: state.icon)
                .foregroundStyle(state.color)
            Text(title)
            Spacer()
            Text(state.label)
                .font(.system(size: 11))
                .foregroundStyle(state.color)
            if state != .granted {
                Button("Mở System Settings", action: action).controlSize(.small)
            }
        }
    }

    /// Accessibility là quyền nhị phân: chưa cấp thì coi như bị chặn.
    private var accessibilityState: PermissionState {
        accessibilityGranted ? .granted : .denied
    }

    private var microphoneState: PermissionState {
        switch microphoneAccess {
        case .granted: .granted
        case .denied: .denied
        case .undetermined: .notDetermined
        }
    }

    private var speechState: PermissionState {
        switch speechAccess {
        case .authorized: .granted
        case .denied: .denied
        case .notDetermined: .notDetermined
        }
    }

    func refreshPermissions() {
        accessibilityGranted = AppzShortcutMonitor.accessibilityGranted()
        microphoneAccess = AudioRecorder.microphoneAuthorization()
        speechAccess = PermissionGate.speechAccess()
        launchAtLogin = LaunchAtLoginManager.isAppServiceEnabled
    }
}

/// Trạng thái hiển thị của một quyền trong Settings.
private enum PermissionState: Equatable {
    case granted
    case notDetermined
    case denied

    var icon: String {
        switch self {
        case .granted: "checkmark.circle.fill"
        case .notDetermined, .denied: "exclamationmark.triangle.fill"
        }
    }

    var color: Color {
        switch self {
        case .granted: .green
        case .notDetermined: .orange
        case .denied: .red
        }
    }

    var label: String {
        switch self {
        case .granted: "Đã cấp"
        case .notDetermined: "Chưa cấp"
        case .denied: "Bị từ chối"
        }
    }
}
