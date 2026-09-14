import SwiftUI

struct LanguageControlsView: View {
    @ObservedObject var manager: TranslationManager
    let currentSourceLanguage: Language
    let currentTargetLanguage: Language
    let onLanguageChange: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Menu {
                Toggle("Auto detect", isOn: $manager.autoDetectLanguage)
                Divider()
                ForEach(Language.allCases, id: \.self) { language in
                    Button(action: {
                        manager.autoDetectLanguage = false
                        manager.sourceLanguage = language
                        onLanguageChange()
                    }) {
                        HStack {
                            Text(language.name)
                            if currentSourceLanguage == language {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Text(manager.autoDetectLanguage ? "Auto" : currentSourceLanguage.name)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
            }
            .menuStyle(.borderlessButton)

            Button(action: {
                manager.swapLanguages()
                onLanguageChange()
            }) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 9, weight: .bold))
            }
            .buttonStyle(.plain)
            .help("Swap translation direction")
            .accessibilityLabel("Swap translation direction")

            Menu {
                ForEach(Language.allCases, id: \.self) { language in
                    Button(action: {
                        manager.autoDetectLanguage = false
                        manager.targetLanguage = language
                        onLanguageChange()
                    }) {
                        HStack {
                            Text(language.name)
                            if currentTargetLanguage == language {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Text(currentTargetLanguage.name)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
            }
            .menuStyle(.borderlessButton)
        }
        .foregroundColor(.secondary)
        .frame(minWidth: 118)
    }
}
