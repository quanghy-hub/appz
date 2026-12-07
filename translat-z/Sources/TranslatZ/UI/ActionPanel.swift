import AppKit
import AppzTranslation
import AppzUI
import SwiftUI

/// What the action panel shows after a failure, and whether a retry button makes sense.
struct ActionPanelErrorPresentation: Equatable {
    let text: String
    let canRetry: Bool
}

/// Turns any failure into actionable, English copy for the action panel.
/// Cancellation is not an error and produces no presentation.
enum ActionPanelErrorPresenter {
    private static let visionDomain = "com.apple.Vision"
    private static let ocrDomain = "OCRManager"

    static func presentation(for error: Error) -> ActionPanelErrorPresentation? {
        if let engineError = error as? TranslationEngineError {
            guard engineError.kind != .cancelled else { return nil }
            return ActionPanelErrorPresentation(
                text: engineError.userFacingMessage,
                canRetry: engineError.isRetryable || engineError.kind == .authentication
            )
        }
        if error is CancellationError {
            return nil
        }

        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            return nil
        }

        if let actionError = error as? ActionPanelError {
            switch actionError {
            case .imageEncodingFailed:
                return ActionPanelErrorPresentation(
                    text: L10n.string("action.error.imageEncoding"),
                    canRetry: false
                )
            case .downloadsDirectoryUnavailable:
                return ActionPanelErrorPresentation(
                    text: L10n.string("action.error.downloadsUnavailable"),
                    canRetry: true
                )
            }
        }

        if nsError.domain == ocrDomain {
            return ActionPanelErrorPresentation(
                text: L10n.string("action.error.textRecognition"),
                canRetry: true
            )
        }
        if nsError.domain == visionDomain {
            return ActionPanelErrorPresentation(
                text: L10n.string("action.error.noReadableText"),
                canRetry: true
            )
        }

        let reason = nsError.localizedDescription
        let text = reason.isEmpty
            ? L10n.string("action.error.generic")
            : L10n.format("action.error.withReason %@", reason)
        return ActionPanelErrorPresentation(text: text, canRetry: true)
    }
}

public class ActionPanel: AppzPopupPanel {
    public weak var panelActions: PanelActions?
    var onBusyStateChange: ((Bool) -> Void)?
    var onHoverChange: ((Bool) -> Void)?
    var onActivity: (() -> Void)?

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
            panelActions: panelActions,
            busyStateChanged: { [weak self] busy in
                self?.onBusyStateChange?(busy)
            },
            hoverChanged: { [weak self] hovering in
                self?.onHoverChange?(hovering)
            },
            activityOccurred: { [weak self] in
                self?.onActivity?()
            },
            preferredSizeChanged: { [weak self] size in
                self?.resize(to: size)
            }
        ))
        contentView = hostingView
    }

    /// Grows/shrinks around the top-left corner so the panel stays anchored where it appeared.
    private func resize(to size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let current = frame
        guard abs(current.width - size.width) > 0.5 || abs(current.height - size.height) > 0.5 else { return }
        let topLeft = NSPoint(x: current.minX, y: current.maxY)
        let next = NSRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height)
        setFrame(next, display: true, animate: true)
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
    let busyStateChanged: (Bool) -> Void
    let hoverChanged: (Bool) -> Void
    let activityOccurred: () -> Void
    let preferredSizeChanged: (CGSize) -> Void

    @MacroFreeState private var isWorking = false
    @MacroFreeState private var errorMessage: String?
    @MacroFreeState private var canRetryError = false
    @MacroFreeState private var retryAction: (() -> Void)?
    @MacroFreeState private var ocrTask: Task<Void, Never>?
    @MacroFreeState private var errorDismissTask: Task<Void, Never>?

    var body: some View {
        Group {
            if let message = errorMessage {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                            .font(.system(size: 13))
                        Text(message)
                            .font(.system(size: 11))
                            .foregroundColor(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if canRetryError, let retryAction {
                        HStack {
                            Spacer()
                            Button {
                                errorMessage = nil
                                canRetryError = false
                                errorDismissTask?.cancel()
                                retryAction()
                            } label: {
                                Text(L10n.string("action.retry"))
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help(L10n.string("action.retry.help"))
                            .accessibilityLabel(L10n.string("action.retry"))
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 6) {
                    switch selection.kind {
                    case let .text(text):
                        iconButton("character.book.closed", help: L10n.string("action.help.translate")) {
                            translate(text)
                        }
                        iconButton("doc.on.doc", help: L10n.string("action.help.copy")) {
                            ActionPanelActionHandler.copyText(text, panelActions: panelActions)
                            close()
                        }
                        iconButton("doc.on.clipboard", help: L10n.string("action.help.paste")) {
                            SelectionManager.pasteText(
                                text,
                                into: selection.sourceProcessIdentifier,
                                clipboardManager: panelActions?.clipboardManager
                            )
                            close()
                        }
                        iconButton("magnifyingglass", help: L10n.string("action.help.search")) {
                            search(text)
                            close()
                        }
                    case let .image(image, data):
                        iconButton("arrow.down.circle", help: L10n.string("action.help.download")) {
                            saveImage(image, data: data)
                        }
                        iconButton("doc.on.doc", help: L10n.string("action.help.copy")) {
                            ActionPanelActionHandler.copyImage(image, data: data, panelActions: panelActions)
                            close()
                        }
                        iconButton("text.viewfinder", help: L10n.string("action.help.ocr")) {
                            runOCR(image, shouldSearch: false)
                        }
                        iconButton("magnifyingglass", help: L10n.string("action.help.google")) {
                            runOCR(image, shouldSearch: true)
                        }
                    }
                }
            }
        }
        .padding(8)
        .background(MacVisualEffectView().cornerRadius(UIConstants.Layout.cornerRadius))
        .frame(width: errorMessage == nil ? UIConstants.Panel.actionWidth : UIConstants.Panel.actionErrorWidth)
        .frame(minHeight: errorMessage == nil ? UIConstants.Panel.actionHeight : UIConstants.Panel.actionErrorHeight)
        .fixedSize(horizontal: false, vertical: true)
        .onHover { hovering in
            hoverChanged(hovering)
        }
        .background(PanelKeyMonitor { _ in
            activityOccurred()
            return false
        })
        .onChange(of: isBusy) { _, busy in
            busyStateChanged(busy)
        }
        .onChange(of: errorMessage) { _, _ in
            preferredSizeChanged(preferredSize)
        }
        .onDisappear {
            ocrTask?.cancel()
            errorDismissTask?.cancel()
        }
    }

    private var isBusy: Bool {
        isWorking || errorMessage != nil
    }

    private var preferredSize: CGSize {
        guard errorMessage != nil else {
            return CGSize(width: UIConstants.Panel.actionWidth, height: UIConstants.Panel.actionHeight)
        }
        return CGSize(width: UIConstants.Panel.actionErrorWidth, height: UIConstants.Panel.actionErrorHeight)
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
            .cornerRadius(UIConstants.Layout.smallRadius)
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
        guard let url = SearchURLBuilder.googleSearchURL(for: text) else { return }
        NSWorkspace.shared.open(url)
    }

    private func saveImage(_ image: NSImage, data: Data?) {
        do {
            try ActionPanelActionHandler.saveImage(image, data: data)
            close()
        } catch {
            reportError(error, retry: {
                saveImage(image, data: data)
            })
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
                    reportError(error, retry: {
                        runOCR(image, shouldSearch: shouldSearch)
                    })
                }
            }
        }
    }

    private func reportError(_ error: Error, retry: (() -> Void)? = nil) {
        guard let presentation = ActionPanelErrorPresenter.presentation(for: error) else {
            // Cancellation is not a failure: reuse the idle state without surfacing an error.
            errorMessage = nil
            canRetryError = false
            retryAction = nil
            return
        }

        NSSound.beep()
        errorMessage = presentation.text
        canRetryError = presentation.canRetry && retry != nil
        retryAction = retry
        errorDismissTask?.cancel()
        errorDismissTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                errorMessage = nil
                canRetryError = false
                retryAction = nil
            }
        }
    }

    private func close() {
        panel?.orderOut(nil)
    }
}
