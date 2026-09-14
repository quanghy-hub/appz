import SwiftUI

struct OfflineSettingsTab: View {
    @ObservedObject var manager: TranslationManager
    @ObservedObject var store: OfflineTranslationStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SettingsSectionTitle(title: String(localized: "offline.title"))

                Toggle(String(localized: "offline.enable"), isOn: $manager.offlineTranslationEnabled)
                    .toggleStyle(.checkbox)
                    .accessibilityLabel(String(localized: "offline.enable"))
                    .help(String(localized: "offline.enable.help"))

                SettingsInfoRow(text: String(localized: "offline.enable.info"))

                Divider().padding(.vertical, 4)

                statusSection

                Divider().padding(.vertical, 4)

                SettingsSectionTitle(title: String(localized: "offline.details.title"))
                SettingsInfoRow(text: String(localized: "offline.details.info"))

                HStack {
                    Text(String(localized: "offline.pair"))
                        .font(.system(size: UIConstants.Font.body))
                    Spacer()
                    Text("en → vi (Bergamot)")
                        .font(.system(size: UIConstants.Font.body, weight: .medium))
                        .foregroundColor(.secondary)
                }

                HStack {
                    Text(String(localized: "offline.engine"))
                    Spacer()
                    Text(store.status.host)
                        .foregroundColor(.secondary)
                }
                .font(.system(size: UIConstants.Font.body))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
    }

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(String(localized: "offline.status"))
                    .font(.system(size: UIConstants.Font.body, weight: .semibold))
                Spacer()
                statusBadge
            }

            if store.status.state == .downloading {
                ProgressView(value: Double(store.status.step), total: Double(max(store.status.totalSteps, 1)))
                    .progressViewStyle(.linear)
                    .accessibilityLabel(String(localized: "offline.downloading"))
                Text(store.status.label)
                    .font(.system(size: UIConstants.Font.small))
                    .foregroundColor(.secondary)
                Text("\(store.status.step)/\(store.status.totalSteps)")
                    .font(.system(size: UIConstants.Font.caption))
                    .foregroundColor(.secondary)
            }

            if !store.status.error.isEmpty {
                Text(store.status.error)
                    .font(.system(size: UIConstants.Font.small))
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if store.status.installed {
                Label(String(localized: "offline.installed"), systemImage: "checkmark.circle.fill")
                    .font(.system(size: UIConstants.Font.body))
                    .foregroundColor(.green)
            } else {
                Label(String(localized: "offline.notInstalled"), systemImage: "exclamationmark.circle")
                    .font(.system(size: UIConstants.Font.body))
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 10) {
                Button(String(localized: "offline.download")) {
                    store.startDownload()
                }
                .disabled(store.status.state == .downloading)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityLabel(String(localized: "offline.download"))

                Button(String(localized: "offline.remove")) {
                    Task { await store.removeModel() }
                }
                .disabled(!store.status.installed || store.status.state == .downloading)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(String(localized: "offline.remove"))

                if store.status.state == .downloading {
                    Button(String(localized: "offline.cancel")) {
                        store.cancelDownload()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            SettingsInfoRow(text: String(localized: "offline.download.info"))
        }
        .padding(10)
        .background(Color.primary.opacity(UIConstants.Opacity.card))
        .cornerRadius(UIConstants.Layout.smallRadius)
    }

    private var statusBadge: some View {
        let state = store.status.state
        let color: Color = switch state {
        case .ready: .green
        case .downloading: .orange
        case .error: .red
        case .idle: .secondary
        }
        let text: String = switch state {
        case .ready: String(localized: "offline.badge.ready")
        case .downloading: String(localized: "offline.badge.downloading")
        case .error: String(localized: "offline.badge.error")
        case .idle: String(localized: "offline.badge.idle")
        }
        return Text(text)
            .font(.system(size: UIConstants.Font.caption, weight: .semibold))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(color.opacity(0.15))
            .foregroundColor(color)
            .cornerRadius(6)
            .accessibilityLabel(text)
    }
}
