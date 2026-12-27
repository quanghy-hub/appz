import AppzTranslation
import AppzUI
import SwiftUI

struct APISettingsTab: View {
    @ObservedObject var manager: TranslationManager

    @State private var appIdDraft = CredentialDraft(committed: "")
    @State private var appKeyDraft = CredentialDraft(committed: "")
    @State private var isKeyRevealed = false
    @State private var status: CredentialStatus = .idle
    @State private var testTask: Task<Void, Never>?

    private enum CredentialStatus: Equatable {
        case idle
        case saved
        case testing
        case success
        case failure(String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppzSettingsMetrics.sectionSpacing) {
            SettingsSectionTitle(title: L10n.string("settings.api.accountTitle"))

            Text(L10n.string("settings.api.blankInfo"))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)

            credentialField(title: L10n.string("settings.api.appId")) {
                TextField(L10n.string("settings.api.appId"), text: $appIdDraft.text)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { saveAll() }
            }

            credentialField(title: L10n.string("settings.api.appKey")) {
                HStack(spacing: 6) {
                    Group {
                        if isKeyRevealed {
                            TextField(L10n.string("settings.api.appKey"), text: $appKeyDraft.text)
                        } else {
                            SecureField(L10n.string("settings.api.appKey"), text: $appKeyDraft.text)
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { saveAll() }

                    Button {
                        isKeyRevealed.toggle()
                    } label: {
                        Image(systemName: isKeyRevealed ? "eye.slash" : "eye")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: UIConstants.Layout.minimumHitTarget, height: UIConstants.Layout.minimumHitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.string(isKeyRevealed ? "settings.api.hideKey" : "settings.api.showKey"))
                    .accessibilityLabel(L10n.string(isKeyRevealed ? "settings.api.hideKey" : "settings.api.showKey"))
                }
            }

            HStack(spacing: 8) {
                Button {
                    saveAll()
                } label: {
                    Text(L10n.string("settings.api.save"))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(!isDirty)

                Button {
                    testConnection()
                } label: {
                    Text(L10n.string("settings.api.test"))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(status == .testing)

                if status == .testing {
                    ProgressView()
                        .scaleEffect(0.55)
                        .frame(width: 14, height: 14)
                }

                statusLabel
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            appIdDraft = CredentialDraft(committed: manager.youdaoAppId)
            appKeyDraft = CredentialDraft(committed: manager.youdaoAppKey)
        }
        .onDisappear {
            testTask?.cancel()
        }
        .onChange(of: appIdDraft.text) { _, _ in
            resetTransientStatus()
        }
        .onChange(of: appKeyDraft.text) { _, _ in
            resetTransientStatus()
        }
    }

    private var isDirty: Bool {
        appIdDraft.isDirty || appKeyDraft.isDirty
    }

    private func credentialField(title: String, @ViewBuilder field: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)
            field()
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch status {
        case .idle:
            EmptyView()
        case .saved:
            statusText(L10n.string("settings.api.saved"), color: .secondary)
        case .testing:
            statusText(L10n.string("settings.api.testing"), color: .secondary)
        case .success:
            statusText(L10n.string("settings.api.testSuccess"), color: .green)
        case let .failure(message):
            statusText(L10n.format("settings.api.testFailed %@", message), color: .red)
        }
    }

    private func statusText(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(color)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func resetTransientStatus() {
        switch status {
        case .saved, .success, .failure:
            status = .idle
        case .idle, .testing:
            break
        }
    }

    private func saveAll() {
        let appId = appIdDraft.commit()
        let appKey = appKeyDraft.commit()
        var failed = false
        if let appId {
            manager.youdaoAppId = appId
            if manager.youdaoAppId != appId {
                appIdDraft = CredentialDraft(committed: manager.youdaoAppId)
                failed = true
            }
        }
        if let appKey {
            manager.youdaoAppKey = appKey
            if manager.youdaoAppKey != appKey {
                appKeyDraft = CredentialDraft(committed: manager.youdaoAppKey)
                failed = true
            }
        }
        if failed {
            status = .failure("Keychain save failed")
        } else if appId != nil || appKey != nil {
            status = .saved
        }
    }

    private func testConnection() {
        saveAll()
        guard !manager.youdaoAppId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !manager.youdaoAppKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            status = .failure(L10n.string("settings.api.credentialsRequired"))
            return
        }

        testTask?.cancel()
        status = .testing
        testTask = Task {
            do {
                _ = try await manager.testYoudaoConnection()
                guard !Task.isCancelled else { return }
                status = .success
            } catch {
                guard !Task.isCancelled else { return }
                let message = (error as? TranslationEngineError)?.userFacingMessage ?? error.localizedDescription
                status = .failure(message)
            }
        }
    }
}
