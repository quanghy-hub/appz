import AppKit
import Foundation

@MainActor
final class AppActionCoordinator {
    private let manager: TranslationManager
    private let appSettings: AppSettings
    private let clipboardManager: ClipboardManager
    private let clipboardHistoryStore: ClipboardHistoryStore
    private let windowManager: PanelWindowManager

    init(
        manager: TranslationManager,
        appSettings: AppSettings,
        clipboardManager: ClipboardManager,
        clipboardHistoryStore: ClipboardHistoryStore,
        windowManager: PanelWindowManager
    ) {
        self.manager = manager
        self.appSettings = appSettings
        self.clipboardManager = clipboardManager
        self.clipboardHistoryStore = clipboardHistoryStore
        self.windowManager = windowManager
    }

    func handleSelectionTranslate() {
        Task {
            let selection = await captureSelectionWithClipboardPause()

            await MainActor.run {
                if let selection,
                   case let .text(selectedText) = selection.kind,
                   !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    self.windowManager.showTranslation(selectedText)
                } else if let selection {
                    self.windowManager.showActionPanel(for: selection)
                } else {
                    self.windowManager.showPanelNearMouse()
                }
            }
        }
    }

    func handleHoverTranslate() {
        Task {
            let recognizedText = await captureScreenRegionText()
            await MainActor.run {
                if let recognizedText,
                   !recognizedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    self.windowManager.showTranslation(recognizedText)
                } else {
                    self.windowManager.showPanelNearMouse()
                }
            }
        }
    }

    func handleSearchSelection() {
        Task {
            let selection = await captureSelectionWithClipboardPause()
            guard let selection,
                  case let .text(text) = selection.kind
            else {
                await MainActor.run {
                    NSSound.beep()
                }
                return
            }

            let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
            var components = URLComponents(string: "https://www.google.com/search")
            components?.queryItems = [URLQueryItem(name: "q", value: query)]

            guard !query.isEmpty,
                  let url = components?.url
            else {
                await MainActor.run {
                    NSSound.beep()
                }
                return
            }

            await MainActor.run {
                _ = NSWorkspace.shared.open(url)
            }
        }
    }

    func handleActionPalette() {
        Task {
            let selection = await captureSelectionWithClipboardPause()
            await MainActor.run {
                if let selection {
                    self.windowManager.showActionPanel(for: selection)
                } else {
                    self.windowManager.showPanelNearMouse()
                }
            }
        }
    }

    func startScreenRecording() {
        Task { @MainActor in
            windowManager.actionPanel?.orderOut(nil)
            windowManager.clipboardPanel?.orderOut(nil)
            windowManager.settingsWindow?.orderOut(nil)

            let result = await ScreenRecordingService.shared.startRecording(
                settings: ScreenRecordingSettings.shared
            )

            switch result {
            case .saved, .cancelled:
                break
            case .alreadyRecording, .invalidOutputDirectory, .failed:
                NSSound.beep()
            }
        }
    }

    func handleClipzCapture() {
        Task {
            windowManager.actionPanel?.orderOut(nil)
            windowManager.clipboardPanel?.orderOut(nil)

            guard let capture = await ScreenCaptureService.shared.captureScreenRegionContent(prefix: "TranslatZ-Capture") else {
                return
            }

            await MainActor.run {
                let content = ClipboardContent.image(capture.image, capture.data)
                clipboardManager.writeToClipboard(content)
                clipboardHistoryStore.add(content)
            }
        }
    }

    func handleClipzWindowCapture() {
        Task {
            windowManager.actionPanel?.orderOut(nil)
            windowManager.clipboardPanel?.orderOut(nil)

            guard let capture = await ScreenCaptureService.shared.captureWindowContent(prefix: "TranslatZ-Capture") else {
                return
            }

            await MainActor.run {
                let content = ClipboardContent.image(capture.image, capture.data)
                clipboardManager.writeToClipboard(content)
                clipboardHistoryStore.add(content)
            }
        }
    }

    func handleClipzOCR() {
        Task {
            windowManager.actionPanel?.orderOut(nil)
            windowManager.clipboardPanel?.orderOut(nil)

            guard let recognizedText = await captureScreenRegionText(),
                  !recognizedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                await MainActor.run {
                    NSSound.beep()
                }
                return
            }
        }
    }

    private func captureSelectionWithClipboardPause() async -> CapturedSelection? {
        windowManager.actionPanel?.orderOut(nil)

        let wasMonitoringClipboard = clipboardManager.isMonitoring
        if wasMonitoringClipboard {
            clipboardManager.stopMonitoring()
        }
        defer {
            if wasMonitoringClipboard {
                clipboardManager.startMonitoring()
            }
        }

        return await SelectionManager.captureSelection()
    }

    private func captureScreenRegionText() async -> String? {
        windowManager.actionPanel?.orderOut(nil)

        guard let image = await ScreenCaptureService.shared.captureScreenRegionImage() else {
            return nil
        }

        guard let recognizedText = await (try? OCRManager.recognizeText(in: image))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        else {
            return nil
        }

        if !recognizedText.isEmpty {
            clipboardManager.writeToClipboard(recognizedText)
            clipboardHistoryStore.addOCRText(recognizedText)
        }

        return recognizedText
    }
}
