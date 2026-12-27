import SwiftUI

struct SourceSectionView: View {
    @Binding var sourceText: String
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(L10n.string("panel.source.title"))
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.secondary.opacity(0.8))
                Spacer()
                if !sourceText.isEmpty {
                    Button(action: onClear) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary.opacity(0.5))
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.string("action.clear"))
                }
            }

            TextEditor(text: $sourceText)
                .font(.system(size: 12))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.primary.opacity(0.04))
        .cornerRadius(10)
    }
}

struct TargetSectionView: View {
    let translatedText: String
    var fallbackNotice: String?
    let isLoading: Bool
    let errorMessage: String?
    let canRetryError: Bool
    let isCopied: Bool
    let onCopy: () -> Void
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(L10n.string("panel.target.title"))
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.secondary.opacity(0.8))
                Spacer()

                if isLoading {
                    ProgressView()
                        .scaleEffect(0.4)
                        .frame(width: 10, height: 10)
                } else if !translatedText.isEmpty {
                    Button(action: onCopy) {
                        HStack(spacing: 3) {
                            Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 9))
                            Text(isCopied ? L10n.string("panel.target.copied") : L10n.string("panel.target.copy"))
                                .font(.system(size: 9, weight: .bold))
                        }
                        .foregroundColor(.accentColor)
                        .padding(.horizontal, 4)
                        .frame(minHeight: 24)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isCopied ? L10n.string("panel.target.copied") : L10n.string("panel.target.copy"))
                }
            }

            if let errorMessage {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                                .font(.system(size: 11))
                            Text(errorMessage)
                                .font(.system(size: 12))
                                .foregroundColor(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                            if canRetryError {
                                Button(action: onRetry) {
                                    Text(L10n.string("action.retry"))
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .frame(minHeight: 24)
                                .accessibilityLabel(L10n.string("action.retry"))
                            }
                        }

                        if !translatedText.isEmpty {
                            translationText
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    translationText
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.primary.opacity(0.04))
        .cornerRadius(10)
    }

    private var translationText: some View {
        VStack(alignment: .leading, spacing: fallbackNotice == nil ? 0 : 4) {
            Text(translatedText.isEmpty ? L10n.string("panel.target.waiting") : translatedText)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(translatedText.isEmpty ? .secondary : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)

            if let fallbackNotice {
                Text(fallbackNotice)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}
