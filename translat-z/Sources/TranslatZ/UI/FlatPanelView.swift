import AppKit
import AppzUI
import SwiftUI

struct FlatPanelView: View {
    @ObservedObject var manager: TranslationManager
    @ObservedObject var appSettings: AppSettings
    var panel: NSPanel?

    @MacroFreeState private var sourceText: String = ""
    @MacroFreeState private var translatedText: String = ""
    @MacroFreeState private var fallbackNotice: String?
    @MacroFreeState private var isLoading: Bool = false
    @MacroFreeState private var errorMessage: String?
    @MacroFreeState private var isCopied: Bool = false
    @MacroFreeState private var displayedSourceLanguage: Language?
    @MacroFreeState private var displayedTargetLanguage: Language?
    @MacroFreeState private var debounceTranslationTask: Task<Void, Never>?
    @MacroFreeState private var activeTranslationTask: Task<Void, Never>?
    @MacroFreeState private var translationRequestID: Int = 0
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

            if !manager.hasAccessibilityAccess || PermissionManager.shared.anyMissing {
                AccessibilityPermissionBanner(manager: manager)
            }
        }
        .padding(12)
        .frame(minWidth: 280, maxWidth: .infinity, minHeight: 180, maxHeight: .infinity)
        .background(MacVisualEffectView().cornerRadius(14))
        .onHover { isHovering in
            TranslationPanelNotifier.shared.hoverChanged(isHovering)
        }
        .onAppear {
            manager.checkAccessibilityAccess()
            PermissionManager.shared.checkPermissions()
            syncDisplayedLanguages()
        }
        .onReceive(TranslationPanelNotifier.shared.triggerSubject) { request in
            replaceSourceTextAndTranslate(request.text)
        }
        .onReceive(NotificationCenter.default.publisher(for: .triggerTranslationNotification)) { notification in
            if let text = notification.userInfo?["text"] as? String {
                replaceSourceTextAndTranslate(text)
            }
        }
        .onDisappear {
            debounceTranslationTask?.cancel()
            activeTranslationTask?.cancel()
            panelFitTask?.cancel()
        }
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
                    isCopied: isCopied,
                    onCopy: copyTranslation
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
            try? await Task.sleep(nanoseconds: 500_000_000) // 500ms debounce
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
        translationRequestID += 1
        isLoading = false
    }

    private func clearTranslationState() {
        translatedText = ""
        fallbackNotice = nil
        errorMessage = nil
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
        translationRequestID += 1
        let requestID = translationRequestID

        isLoading = true
        errorMessage = nil

        activeTranslationTask = Task {
            do {
                let result = try await manager.translate(text: textToTranslate)
                await MainActor.run {
                    guard requestID == translationRequestID, !Task.isCancelled else { return }
                    translatedText = result.text
                    fallbackNotice = result.fallbackNotice
                    displayedSourceLanguage = result.sourceLanguage
                    displayedTargetLanguage = result.targetLanguage
                    isLoading = false
                    activeTranslationTask = nil
                    schedulePanelFit()
                }
            } catch {
                await MainActor.run {
                    guard requestID == translationRequestID, !Task.isCancelled else { return }
                    errorMessage = error.localizedDescription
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
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(translatedText, forType: .string)

        isCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            isCopied = false
        }
    }

    private func schedulePanelFit() {
        panelFitTask?.cancel()
        panelFitTask = Task {
            try? await Task.sleep(nanoseconds: 80_000_000)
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
