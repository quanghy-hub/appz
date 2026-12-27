import AppzTranslation
import SwiftUI

struct LanguageControlsView: View {
    @ObservedObject var manager: TranslationManager
    let currentSourceLanguage: Language
    let currentTargetLanguage: Language
    let onLanguageChange: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Menu {
                Toggle(L10n.string("language.autoDetect"), isOn: $manager.autoDetectLanguage)
                Divider()
                ForEach(Language.allCases, id: \.self) { language in
                    Button {
                        manager.autoDetectLanguage = false
                        manager.sourceLanguage = language
                        onLanguageChange()
                    } label: {
                        HStack {
                            Text(language.localizedName)
                            if currentSourceLanguage == language {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Text(manager.autoDetectLanguage ? L10n.string("language.auto") : currentSourceLanguage.localizedName)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .frame(height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .accessibilityLabel(L10n.string("language.source"))

            Button {
                manager.swapLanguages()
                onLanguageChange()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 9, weight: .bold))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.string("language.swapDirection"))
            .accessibilityLabel(L10n.string("language.swapDirection"))

            Menu {
                ForEach(Language.allCases, id: \.self) { language in
                    Button {
                        manager.autoDetectLanguage = false
                        manager.targetLanguage = language
                        onLanguageChange()
                    } label: {
                        HStack {
                            Text(language.localizedName)
                            if currentTargetLanguage == language {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Text(currentTargetLanguage.localizedName)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .frame(height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .accessibilityLabel(L10n.string("language.target"))
        }
        .foregroundColor(.secondary)
        .frame(minWidth: 118)
    }
}
