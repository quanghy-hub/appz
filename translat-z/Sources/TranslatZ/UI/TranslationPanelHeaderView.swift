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
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.secondary.opacity(0.7))
            }
            .buttonStyle(.plain)
            .help(appSettings.showOnlyTranslation ? "Show original text" : "Hide original text")
            .accessibilityLabel(appSettings.showOnlyTranslation ? "Show original text" : "Hide original text")

            Spacer()
                .frame(width: 8)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.secondary.opacity(0.7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(.bottom, 2)
    }

    private var engineMenu: some View {
        Menu {
            ForEach(manager.availableEngines, id: \.self) { engine in
                Button(action: {
                    manager.activeEngineName = engine
                    onEngineChange()
                }) {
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
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.06))
            .cornerRadius(6)
        }
        .menuStyle(.borderlessButton)
    }
}
