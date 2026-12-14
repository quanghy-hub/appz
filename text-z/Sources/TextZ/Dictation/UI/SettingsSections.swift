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
        preferences.vocabulary = vocabularyText
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        vocabularyNotice = SettingsNotice(L10n.format("dictation.vocabulary.savedFormat", preferences.vocabulary.count))
    }

    // MARK: Quyền

    /// Mỗi quyền một hành động duy nhất (chỉ mở System Settings khi đã bị từ chối) và một nút
    /// "Kiểm tra lại" dùng chung ở cuối, thay vì lặp lại lệnh mở từng pane ở hai nơi.
    var permissionSection: some View {
        AppzSettingsCard(title: L10n.string("dictation.permission.title"), icon: "lock.shield") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                permissionRow(title: "Accessibility", state: accessibilityState, action: permissions.openAccessibilitySettings)
                Text(L10n.string("dictation.permission.accessibilityHelp"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                permissionRow(title: "Microphone", state: microphoneState, action: permissions.openMicrophoneSettings)
                permissionRow(title: "Speech Recognition", state: speechState, action: permissions.openSpeechSettings)
                if speechState == .denied {
                    Text(L10n.string("dictation.permission.speechDeniedHelp"))
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Text(L10n.string("dictation.permission.notGrantedNote"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.string("dictation.permission.recheckButton")) { refreshPermissions() }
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
                    .accessibilityLabel(L10n.format("dictation.permission.statusFormat", title, state.label))
                // Chỉ quyền đã bị từ chối mới cần mở System Settings; chưa cấp thì macOS còn hỏi được.
                if state == .denied {
                    Button(L10n.string("dictation.permission.openSettingsButton"), action: action)
                        .controlSize(.small)
                        .accessibilityLabel(L10n.format("dictation.permission.openSettingsAccessibilityFormat", title))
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
    }
}

/// Thuộc tính SwiftUI của trạng thái quyền; enum và `label` thuần nằm ở DictationCore.
extension SettingsPermissionState {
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
}
