import AppKit
import AppzClipboard
import AppzTranslation
import AppzUI
import Combine
import SwiftUI

extension Notification.Name {
    /// Posted by `FlatPanel.orderOut` because AppKit does not expose an "ordered off screen" notification
    /// on all SDKs and SwiftUI's `onDisappear` is not called for `orderOut`.
    static let flatPanelDidHide = Notification.Name("com.best.translatz.flatPanelDidHide")
}

struct FlatPanelView: View {
    @ObservedObject var manager: TranslationManager
    @ObservedObject var appSettings: AppSettings
    var panel: NSPanel?
    var permissionManager: PermissionManager
    var panelNotifier: TranslationPanelNotifier

    init(
        manager: TranslationManager,
        appSettings: AppSettings,
        panel: NSPanel? = nil,
        permissionManager: PermissionManager,
        panelNotifier: TranslationPanelNotifier
    ) {
        self.manager = manager
        self.appSettings = appSettings
        self.panel = panel
        self.permissionManager = permissionManager
        self.panelNotifier = panelNotifier
    }

    @MacroFreeState private var sourceText: String = ""
    @MacroFreeState private var translatedText: String = ""
    @MacroFreeState private var fallbackNotice: String?
    @MacroFreeState private var isLoading: Bool = false
    @MacroFreeState private var errorMessage: String?
    @MacroFreeState private var canRetryError: Bool = false
    @MacroFreeState private var isCopied: Bool = false
    @MacroFreeState private var displayedSourceLanguage: Language?
    @MacroFreeState private var displayedTargetLanguage: Language?
    @MacroFreeState private var debounceTranslationTask: Task<Void, Never>?
    @MacroFreeState private var activeTranslationTask: Task<Void, Never>?
    @MacroFreeState private var requestGuard = TranslationRequestGuard()
    @MacroFreeState private var copiedTracker = TranslationPanelCopiedState()
    @MacroFreeState private var panelFitTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 10) {
            TranslationPanelHeaderView(
                manager: manager,
                appSettings: appSettings,
                currentSourceLanguage: currentSourceLanguage,
                currentTargetLanguage: currentTargetLanguage,
                onEngineChange: triggerTranslation,
                onLanguageChange: {
                    syncDisplayedLanguages()
                    triggerTranslation()
                },
                onToggleOriginal: {
                    appSettings.showOnlyTranslation.toggle()
                    schedulePanelFit()
                },
                onClose: {
                    panel?.orderOut(nil)
                }
            )

            translationSections

            if !manager.hasAccessibilityAccess || permissionManager.anyMissing {
                AccessibilityPermissionBanner(manager: manager)
            }
        }
        .padding(12)
        .frame(minWidth: 280, maxWidth: .infinity, minHeight: 180, maxHeight: .infinity)
        .background(MacVisualEffectView().cornerRadius(14))
        .onHover { isHovering in
            panelNotifier.hoverChanged(isHovering)
        }
        .onAppear {
            manager.checkAccessibilityAccess()
            permissionManager.checkPermissions()
            syncDisplayedLanguages()
        }
        .onReceive(panelNotifier.triggerSubject) { request in
            replaceSourceTextAndTranslate(request.text)
        }
        .onReceive(NotificationCenter.default.publisher(for: .flatPanelDidHide)) { notification in
            handlePanelDidHide(notification)
        }
        .onDisappear {
            cancelInFlightTasks()
        }
    }

    private func handlePanelDidHide(_ notification: Notification) {
        guard let panel, let hiddenPanel = notification.object as? NSPanel, hiddenPanel === panel else { return }
        cancelInFlightTasks()
    }

    private func cancelInFlightTasks() {
        debounceTranslationTask?.cancel()
        activeTranslationTask?.cancel()
        panelFitTask?.cancel()
        copiedTracker.cancel()
    }

    private var currentSourceLanguage: Language {
        displayedSourceLanguage ?? manager.sourceLanguage
    }

    private var currentTargetLanguage: Language {
        displayedTargetLanguage ?? manager.targetLanguage
    }

    private var sourceTextBinding: Binding<String> {
        Binding(
            get: { sourceText },
            set: { newValue in
                updateSourceTextFromEditor(newValue)
            }
        )
    }

    private var panelSizer: TranslationPanelSizer {
        TranslationPanelSizer(
            showOnlyTranslation: appSettings.showOnlyTranslation,
            hasAccessibilityAccess: manager.hasAccessibilityAccess,
            sourceText: sourceText,
            translatedText: translatedText,
            errorMessage: errorMessage
        )
    }

    private var translationSections: some View {
        GeometryReader { proxy in
            let sourceHeight = panelSizer.sourceSectionHeight(for: proxy.size)

            VStack(spacing: appSettings.showOnlyTranslation ? 0 : 8) {
                if !appSettings.showOnlyTranslation {
                    SourceSectionView(sourceText: sourceTextBinding, onClear: clearSourceText)
                        .frame(height: sourceHeight)
                }

                TargetSectionView(
                    translatedText: translatedText,
                    fallbackNotice: fallbackNotice,
                    isLoading: isLoading,
                    errorMessage: errorMessage,
                    canRetryError: canRetryError,
                    isCopied: isCopied,
                    onCopy: copyTranslation,
                    onRetry: triggerTranslation
                )
                .frame(minHeight: 72, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minHeight: appSettings.showOnlyTranslation ? 80 : 160, maxHeight: .infinity)
    }

    private func scheduleAutoTranslation() {
        debounceTranslationTask?.cancel()
        debounceTranslationTask = Task {
            try? await Task.sleep(nanoseconds: UIConstants.Timing.debounceTranslation)
            guard !Task.isCancelled else { return }
            triggerTranslation()
        }
    }

    private func updateSourceTextFromEditor(_ text: String) {
        sourceText = text
        invalidateActiveTranslation()
        schedulePanelFit()

        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            clearTranslationState()
        } else {
            translatedText = ""
            fallbackNotice = nil
            errorMessage = nil
            scheduleAutoTranslation()
        }
    }

    private func replaceSourceTextAndTranslate(_ text: String) {
        debounceTranslationTask?.cancel()
        sourceText = text
        schedulePanelFit()
        triggerTranslation()
    }

    private func clearSourceText() {
        debounceTranslationTask?.cancel()
        sourceText = ""
        invalidateActiveTranslation()
        clearTranslationState()
        schedulePanelFit()
    }

    private func invalidateActiveTranslation() {
        activeTranslationTask?.cancel()
        activeTranslationTask = nil
        requestGuard.invalidate()
        isLoading = false
    }

    private func clearTranslationState() {
        translatedText = ""
        fallbackNotice = nil
        errorMessage = nil
        canRetryError = false
        displayedSourceLanguage = nil
        displayedTargetLanguage = nil
    }

    private func triggerTranslation() {
        debounceTranslationTask?.cancel()

        let textToTranslate = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !textToTranslate.isEmpty else {
            invalidateActiveTranslation()
            clearTranslationState()
            return
        }

        activeTranslationTask?.cancel()
        let requestID = requestGuard.nextRequestID()

        isLoading = true
        errorMessage = nil
        canRetryError = false

        activeTranslationTask = Task {
            do {
                let result = try await manager.translate(text: textToTranslate)
                await MainActor.run {
                    guard requestGuard.isValid(requestID: requestID, isCancelled: Task.isCancelled) else { return }
                    translatedText = result.text
                    fallbackNotice = result.fallbackNotice
                    displayedSourceLanguage = result.sourceLanguage
                    displayedTargetLanguage = result.targetLanguage
                    isLoading = false
                    canRetryError = false
                    activeTranslationTask = nil
                    schedulePanelFit()
                }
            } catch {
                await MainActor.run {
                    guard requestGuard.isValid(requestID: requestID, isCancelled: Task.isCancelled) else { return }
                    if let presentation = ActionPanelErrorPresenter.presentation(for: error) {
                        errorMessage = presentation.text
                        canRetryError = presentation.canRetry
                    } else {
                        errorMessage = nil
                        canRetryError = false
                    }
                    fallbackNotice = nil
                    isLoading = false
                    activeTranslationTask = nil
                    schedulePanelFit()
                }
            }
        }
    }

    private func syncDisplayedLanguages() {
        displayedSourceLanguage = manager.sourceLanguage
        displayedTargetLanguage = manager.targetLanguage
    }

    private func copyTranslation() {
        let pasteboard = NSPasteboard.appGeneral
        pasteboard.clearContents()
        pasteboard.setString(translatedText, forType: .string)

        copiedTracker.markCopied(delay: UIConstants.Timing.copiedReset, onStateChange: { state in
            isCopied = state
        })
    }

    private func schedulePanelFit() {
        panelFitTask?.cancel()
        panelFitTask = Task {
            try? await Task.sleep(nanoseconds: UIConstants.Timing.panelFit)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                fitPanelToText()
            }
        }
    }

    private func fitPanelToText() {
        guard let panel, panel.isVisible else { return }
        let visibleFrame = PanelFrameClamping.visibleFrame(for: panel.screen)
        let width = panelSizer.preferredPanelWidth(in: visibleFrame)
        let height = panelSizer.preferredPanelHeight(for: width, in: visibleFrame)
        let current = panel.frame
        let next = PanelFrameClamping.clampedFrameForPanel(current: current, proposedSize: NSSize(width: width, height: height), screen: panel.screen)
        if abs(current.width - next.width) > 1 || abs(current.height - next.height) > 1 {
            panel.setFrame(next, display: true, animate: false)
        }
    }
}
