import AppKit
import AppzFoundation
import AppzHotKey
import AppzUI
import SwiftUI

// MARK: - Card khởi động, thuật ngữ & quyền

// Tách khỏi SettingsView.swift cho gọn (giới hạn độ dài type body), dùng chung state của SettingsView.

extension SettingsView {
    // MARK: Thuật ngữ

    var vocabularySection: some View {
        AppzSettingsCard(title: "Thuật ngữ tiếng Anh", icon: "textformat") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                Text("Mỗi dòng một từ. Gemini dùng làm custom vocabulary, Groq dùng làm prompt.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $vocabularyText)
                    .font(.system(.callout, design: .monospaced))
                    .frame(height: DictationMetrics.vocabularyEditorHeight)
                    .overlay(
                        RoundedRectangle(cornerRadius: DictationMetrics.vocabularyBorderCornerRadius)
                            .strokeBorder(.quaternary)
                    )
                    .accessibilityLabel("Thuật ngữ tiếng Anh, mỗi dòng một từ")
                    .accessibilityHint("Mỗi dòng một thuật ngữ")
                HStack {
                    SettingsNoticeArea(notice: $vocabularyNotice)
                    Spacer()
                    Button("Lưu thuật ngữ") { saveVocabulary() }
                        .controlSize(.small)
                        .accessibilityLabel("Lưu danh sách thuật ngữ")
                }
            }
        }
    }

    func saveVocabulary() {
        preferences.vocabulary = vocabularyText
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        vocabularyNotice = SettingsNotice("Đã lưu \(preferences.vocabulary.count) thuật ngữ")
    }

    // MARK: Khởi động cùng máy

    var launchSection: some View {
        AppzSettingsCard(title: "Khởi động", icon: "power") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                AppzSettingsRow(title: "Mở Dictation-Z khi đăng nhập") {
                    Toggle("", isOn: Binding(
                        get: { launchAtLogin },
                        set: { setLaunchAtLogin($0) }
                    ))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .accessibilityLabel("Mở Dictation-Z khi đăng nhập")
                }

                Text("Bật để phím tắt sẵn sàng ngay sau khi đăng nhập macOS.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let launchError {
                    Label(launchError, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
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

    // MARK: Quyền

    /// Mỗi quyền một hành động duy nhất (chỉ mở System Settings khi đã bị từ chối) và một nút
    /// "Kiểm tra lại" dùng chung ở cuối, thay vì lặp lại lệnh mở từng pane ở hai nơi.
    var permissionSection: some View {
        AppzSettingsCard(title: "Quyền", icon: "lock.shield") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                permissionRow(title: "Accessibility", state: accessibilityState, action: permissions.openAccessibilitySettings)
                Text("Cần Accessibility để bắt phím tắt toàn hệ thống và dán ⌘V.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                permissionRow(title: "Microphone", state: microphoneState, action: permissions.openMicrophoneSettings)
                permissionRow(title: "Speech Recognition", state: speechState, action: permissions.openSpeechSettings)
                if speechState == .denied {
                    Text("Speech Recognition bị từ chối nên engine Apple không chạy được. "
                        + "Bật lại trong System Settings › Privacy & Security › Speech Recognition.")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Text("Chưa cấp thì macOS sẽ hỏi lại ở lần thu đầu tiên.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Kiểm tra lại") { refreshPermissions() }
                        .controlSize(.small)
                }
            }
        }
    }

    private func permissionRow(
        title: String,
        state: SettingsPermissionState,
        action: @escaping () -> Void
    ) -> some View {
        AppzSettingsRow(title: title) {
            HStack(spacing: AppzSettingsMetrics.rowSpacing - 2) {
                Image(systemName: state.icon)
                    .foregroundStyle(state.color)
                    .accessibilityHidden(true)
                Text(state.label)
                    .font(.caption)
                    .foregroundStyle(state.color)
                    .accessibilityLabel("Trạng thái \(title): \(state.label)")
                // Chỉ quyền đã bị từ chối mới cần mở System Settings; chưa cấp thì macOS còn hỏi được.
                if state == .denied {
                    Button("Mở System Settings", action: action)
                        .controlSize(.small)
                        .accessibilityLabel("Mở System Settings để cấp quyền \(title)")
                }
            }
        }
    }

    /// Accessibility là quyền nhị phân: chưa cấp thì coi như bị chặn.
    var accessibilityState: SettingsPermissionState {
        DictationPermissionMapping.accessibilityState(granted: accessibilityGranted)
    }

    var microphoneState: SettingsPermissionState {
        DictationPermissionMapping.microphoneState(microphoneAccess)
    }

    var speechState: SettingsPermissionState {
        DictationPermissionMapping.speechState(speechAccess)
    }

    func refreshPermissions() {
        permissions.refresh()
        accessibilityGranted = permissions.accessibilityGranted
        microphoneAccess = AudioRecorder.microphoneAuthorization()
        speechAccess = DictationPermissionMapping.speechAccess()
        launchAtLogin = LaunchAtLoginManager.isAppServiceEnabled
    }
}

/// Trạng thái hiển thị của một quyền trong Settings.
enum SettingsPermissionState: Equatable {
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
