import AppzTranslation
import SwiftUI

struct TranslationPanelHeaderView: View {
    @ObservedObject var manager: TranslationManager
    @ObservedObject var appSettings: AppSettings
    let currentSourceLanguage: Language
    let currentTargetLanguage: Language
    let onEngineChange: () -> Void
    let onLanguageChange: () -> Void
    let onToggleOriginal: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack {
            engineMenu

            Spacer()

            LanguageControlsView(
                manager: manager,
                currentSourceLanguage: currentSourceLanguage,
                currentTargetLanguage: currentTargetLanguage,
                onLanguageChange: onLanguageChange
            )

            Spacer()

            Button(action: onToggleOriginal) {
                Image(systemName: appSettings.showOnlyTranslation ? "eye.slash" : "eye")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.secondary.opacity(0.7))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(originalTextToggleHelp)
            .accessibilityLabel(originalTextToggleHelp)

            Spacer()
                .frame(width: 8)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.secondary.opacity(0.7))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.string("panel.header.close"))
            .accessibilityLabel(L10n.string("panel.header.close"))
        }
        .padding(.bottom, 2)
    }

    private var originalTextToggleHelp: String {
        appSettings.showOnlyTranslation
            ? L10n.string("panel.header.showOriginal")
            : L10n.string("panel.header.hideOriginal")
    }

    private var engineMenu: some View {
        Menu {
            ForEach(manager.availableEngines, id: \.self) { engine in
                Button {
                    manager.activeEngineName = engine
                    onEngineChange()
                } label: {
                    HStack {
                        Text(engine)
                        if manager.activeEngineName == engine {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "cpu")
                    .font(.system(size: 10))
                Text(manager.activeEngineName)
                    .font(.system(size: 10, weight: .bold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8))
            }
            .foregroundColor(.secondary)
            .padding(.horizontal, 8)
            .frame(minHeight: 24)
            .background(Color.primary.opacity(0.06))
            .cornerRadius(6)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .accessibilityLabel(L10n.string("settings.engine.provider.title"))
    }
}
