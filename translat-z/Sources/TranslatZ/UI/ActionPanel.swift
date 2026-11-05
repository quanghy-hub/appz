import AppKit
import AppzUI
import SwiftUI

public class ActionPanel: AppzPopupPanel {
    public weak var panelActions: PanelActions?

    public init(
        contentRect: NSRect,
        manager: TranslationManager,
        selection: CapturedSelection,
        panelActions: PanelActions? = nil
    ) {
        self.panelActions = panelActions
        super.init(contentRect: contentRect)

        let hostingView = NSHostingView(rootView: ActionPanelView(
            manager: manager,
            panel: self,
            selection: selection,
            panelActions: panelActions
        ))
        contentView = hostingView
    }

    override public func orderOut(_ sender: Any?) {
        contentView = nil
        super.orderOut(sender)
    }
}

private struct ActionPanelView: View {
    @ObservedObject var manager: TranslationManager
    weak var panel: NSPanel?
    let selection: CapturedSelection
    weak var panelActions: PanelActions?

    @MacroFreeState private var isWorking = false
    @MacroFreeState private var errorMessage: String?
    @MacroFreeState private var ocrTask: Task<Void, Never>?
    @MacroFreeState private var errorDismissTask: Task<Void, Never>?

    var body: some View {
        Group {
            if let errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                        .font(.system(size: 13))
                    Text(errorMessage)
                        .font(.system(size: 11))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
            } else {
                HStack(spacing: 6) {
                    switch selection.kind {
                    case let .text(text):
                        iconButton("character.book.closed", help: "Translate") {
                            translate(text)
                        }
                        iconButton("doc.on.doc", help: "Copy") {
                            ActionPanelActionHandler.copyText(text, panelActions: panelActions)
                            close()
                        }
                        iconButton("doc.on.clipboard", help: "Paste") {
                            SelectionManager.pasteText(text, into: selection.sourceProcessIdentifier)
                            close()
                        }
                        iconButton("magnifyingglass", help: "Search") {
                            search(text)
                            close()
                        }
                    case let .image(image, data):
                        iconButton("arrow.down.circle", help: "Download") {
                            saveImage(image, data: data)
                        }
                        iconButton("doc.on.doc", help: "Copy") {
                            ActionPanelActionHandler.copyImage(image, data: data, panelActions: panelActions)
                            close()
                        }
                        iconButton("text.viewfinder", help: "OCR") {
                            runOCR(image, shouldSearch: false)
                        }
                        iconButton("magnifyingglass", help: "Google") {
                            runOCR(image, shouldSearch: true)
                        }
                    }
                }
            }
        }
        .padding(8)
        .background(MacVisualEffectView().cornerRadius(12))
        .frame(width: 166, height: 48)
        .onDisappear {
            ocrTask?.cancel()
            errorDismissTask?.cancel()
        }
    }

    private func iconButton(_ systemName: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Image(systemName: systemName)
                    .font(.system(size: 15, weight: .semibold))
                    .opacity(isWorking ? 0.35 : 1)
                if isWorking {
                    ProgressView()
                        .scaleEffect(0.45)
                }
            }
            .frame(width: 32, height: 32)
            .background(Color.primary.opacity(0.07))
            .cornerRadius(8)
        }
        .buttonStyle(.plain)
        .disabled(isWorking)
        .help(help)
        .accessibilityLabel(help)
    }

    private func translate(_ text: String) {
        TranslationPanelNotifier.shared.request(text)
        close()
    }

    private func search(_ text: String) {
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.google.com/search?q=\(encoded)")
        else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func saveImage(_ image: NSImage, data: Data?) {
        do {
            try ActionPanelActionHandler.saveImage(image, data: data)
            close()
        } catch {
            reportError(error.localizedDescription)
        }
    }

    private func runOCR(_ image: NSImage, shouldSearch: Bool) {
        isWorking = true
        ocrTask?.cancel()
        ocrTask = Task {
            do {
                let recognizedText = try await OCRManager.recognizeText(in: image)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !Task.isCancelled else { return }

                await MainActor.run {
                    isWorking = false
                    ActionPanelActionHandler.processOCRResult(
                        recognizedText: recognizedText,
                        shouldSearch: shouldSearch,
                        panelActions: panelActions,
                        callbacks: ActionPanelActionHandler.OCRCallbacks(
                            onSearch: { search($0) },
                            onSearchImages: {
                                if let url = URL(string: "https://images.google.com") {
                                    NSWorkspace.shared.open(url)
                                }
                            },
                            onTranslate: { translate($0) }
                        )
                    )
                    close()
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    isWorking = false
                    reportError(error.localizedDescription)
                }
            }
        }
    }

    private func reportError(_ message: String) {
        NSSound.beep()
        errorMessage = message
        errorDismissTask?.cancel()
        errorDismissTask = Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                errorMessage = nil
            }
        }
    }

    private func close() {
        panel?.orderOut(nil)
    }
}
