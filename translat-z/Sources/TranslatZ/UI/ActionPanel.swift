import AppKit
import AppzUI
import SwiftUI

public class ActionPanel: NSPanel {
    public init(contentRect: NSRect, manager: TranslationManager, selection: CapturedSelection) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .floating
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false

        let hostingView = NSHostingView(rootView: ActionPanelView(manager: manager, panel: self, selection: selection))
        contentView = hostingView
    }

    override public var canBecomeKey: Bool {
        true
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

    @MacroFreeState private var isWorking = false

    var body: some View {
        HStack(spacing: 6) {
            switch selection.kind {
            case let .text(text):
                iconButton("character.book.closed", help: "Translate") {
                    translate(text)
                }
                iconButton("doc.on.doc", help: "Copy") {
                    SelectionManager.copyText(text)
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
                    close()
                }
                iconButton("doc.on.doc", help: "Copy") {
                    SelectionManager.copyImage(image, data: data)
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
        .padding(8)
        .background(MacVisualEffectView().cornerRadius(12))
        .frame(width: 166, height: 48)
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
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let fileName = "TranslatZ-\(formatter.string(from: Date())).png"
        let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].appendingPathComponent(fileName)
        let imageData = data ?? image.pngData
        try? imageData?.write(to: url)
    }

    private func runOCR(_ image: NSImage, shouldSearch: Bool) {
        isWorking = true
        Task {
            let recognizedText = await (try? OCRManager.recognizeText(in: image))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            await MainActor.run {
                isWorking = false
                if !recognizedText.isEmpty,
                   let appDelegate = NSApp.delegate as? AppDelegate
                {
                    appDelegate.clipboardManager.writeToClipboard(recognizedText)
                    appDelegate.clipboardHistoryStore.addOCRText(recognizedText)
                }
                if shouldSearch {
                    if recognizedText.isEmpty {
                        if let url = URL(string: "https://images.google.com") {
                            NSWorkspace.shared.open(url)
                        }
                    } else {
                        search(recognizedText)
                    }
                } else if !recognizedText.isEmpty {
                    translate(recognizedText)
                }
                close()
            }
        }
    }

    private func close() {
        panel?.orderOut(nil)
    }
}


