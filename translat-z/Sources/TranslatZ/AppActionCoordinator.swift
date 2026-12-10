import AppKit
import AppzClipboard
import Foundation
import os.log

// MARK: - Dependencies

struct AppActionCoordinatorDependencies: @unchecked Sendable {
    var captureRegionImage: @Sendable () async -> NSImage?
    var recognizeText: @Sendable (NSImage) async throws -> String
    var captureSelection: @Sendable () async -> CapturedSelection?
    var captureRegionContent: @Sendable () async -> (image: NSImage, data: Data?)?
    var captureWindowContent: @Sendable () async -> (image: NSImage, data: Data?)?
    var beep: @Sendable () -> Void
    var openURL: @Sendable (URL) -> Void

    /// Builds the live dependency set from injected providers. The app wires the shared
    /// `ScreenCaptureService`/OCR entry point in here (`AppDelegate`); tests inject stubs.
    @MainActor
    static func makeLive(
        screenCaptureService: ScreenCaptureService,
        recognizeText: @escaping @Sendable (NSImage) async throws -> String
    ) -> AppActionCoordinatorDependencies {
        AppActionCoordinatorDependencies(
            captureRegionImage: { await screenCaptureService.captureScreenRegionImage() },
            recognizeText: recognizeText,
            captureSelection: { await SelectionManager.captureSelection() },
            captureRegionContent: { await screenCaptureService.captureScreenRegionContent(prefix: "TranslatZ-Capture") },
            captureWindowContent: { await screenCaptureService.captureWindowContent(prefix: "TranslatZ-Capture") },
            beep: { NSSound.beep() },
            openURL: { url in _ = NSWorkspace.shared.open(url) }
        )
    }
}

// MARK: - Region OCR Result

enum RegionOCRResult: Equatable {
    case cancelled
    case empty
    case text(String)
}

// MARK: - Coordinator

@MainActor
final class AppActionCoordinator {
    private let appSettings: AppSettings
    private let clipboardManager: ClipboardManager
    private let clipboardHistoryStore: ClipboardHistoryStore
    private let windowManager: PanelWindowManager
    let dependencies: AppActionCoordinatorDependencies

    init(
        manager _: TranslationManager,
        appSettings: AppSettings,
        clipboardManager: ClipboardManager,
        clipboardHistoryStore: ClipboardHistoryStore,
        windowManager: PanelWindowManager,
        dependencies: AppActionCoordinatorDependencies = .appLive
    ) {
        self.appSettings = appSettings
        self.clipboardManager = clipboardManager
        self.clipboardHistoryStore = clipboardHistoryStore
        self.windowManager = windowManager
        self.dependencies = dependencies
    }

    func handleSelectionTranslate() {
        _ = runSelectionTranslate()
    }

    @discardableResult
    func runSelectionTranslate() -> Task<Void, Never> {
        Task {
            let selection = await captureSelectionWithClipboardPause()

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

    func handleHoverTranslate() {
        _ = runHoverTranslate()
    }

    /// What hover translate does with the outcome of the region capture.
    enum HoverTranslateAction: Equatable {
        case translate(String)
        case showEmptyPanel
        case nothing
    }

    /// Cancelling the capture (ESC) must leave the screen untouched; only an empty OCR result opens the empty panel.
    static func hoverTranslateAction(for result: RegionOCRResult) -> HoverTranslateAction {
        switch result {
        case let .text(text): .translate(text)
        case .empty: .showEmptyPanel
        case .cancelled: .nothing
        }
    }

    @discardableResult
    func runHoverTranslate() -> Task<Void, Never> {
        Task {
            let result = await recognizeRegionText(copyToClipboard: false)
            switch Self.hoverTranslateAction(for: result) {
            case let .translate(recognizedText):
                self.windowManager.showTranslation(recognizedText)
            case .showEmptyPanel:
                self.windowManager.showPanelNearMouse()
            case .nothing:
                break
            }
        }
    }

    func handleSearchSelection() {
        _ = runSearchSelection()
    }

    @discardableResult
    func runSearchSelection() -> Task<Void, Never> {
        Task {
            let selection = await captureSelectionWithClipboardPause()
            guard let selection,
                  case let .text(text) = selection.kind
            else {
                dependencies.beep()
                return
            }

            let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
            var components = URLComponents(string: "https://www.google.com/search")
            components?.queryItems = [URLQueryItem(name: "q", value: query)]

            guard !query.isEmpty,
                  let url = components?.url
            else {
                dependencies.beep()
                return
            }

            dependencies.openURL(url)
        }
    }

    func handleActionPalette() {
        _ = runActionPalette()
    }

    @discardableResult
    func runActionPalette() -> Task<Void, Never> {
        Task {
            let selection = await captureSelectionWithClipboardPause()
            if let selection {
                self.windowManager.showActionPanel(for: selection)
            } else {
                self.windowManager.showPanelNearMouse()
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
        _ = runClipzCapture()
    }

    @discardableResult
    func runClipzCapture() -> Task<Void, Never> {
        Task {
            windowManager.actionPanel?.orderOut(nil)
            windowManager.clipboardPanel?.orderOut(nil)

            guard let capture = await dependencies.captureRegionContent() else {
                return
            }

            let content = ClipboardContent.image(capture.image, capture.data)
            clipboardManager.writeToClipboard(content)
            clipboardHistoryStore.add(content)
        }
    }

    func handleClipzWindowCapture() {
        _ = runClipzWindowCapture()
    }

    @discardableResult
    func runClipzWindowCapture() -> Task<Void, Never> {
        Task {
            windowManager.actionPanel?.orderOut(nil)
            windowManager.clipboardPanel?.orderOut(nil)

            guard let capture = await dependencies.captureWindowContent() else {
                return
            }

            let content = ClipboardContent.image(capture.image, capture.data)
            clipboardManager.writeToClipboard(content)
            clipboardHistoryStore.add(content)
        }
    }

    func handleClipzOCR() {
        _ = runClipzOCR()
    }

    @discardableResult
    func runClipzOCR() -> Task<Void, Never> {
        Task {
            windowManager.actionPanel?.orderOut(nil)
            windowManager.clipboardPanel?.orderOut(nil)

            let result = await recognizeRegionText(copyToClipboard: true)
            if case .empty = result {
                dependencies.beep()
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

        return await dependencies.captureSelection()
    }

    func recognizeRegionText(copyToClipboard: Bool) async -> RegionOCRResult {
        windowManager.actionPanel?.orderOut(nil)

        guard let image = await dependencies.captureRegionImage() else {
            return .cancelled
        }

        let recognizedText: String
        do {
            recognizedText = try await dependencies.recognizeText(image)
        } catch {
            os_log(
                .error,
                log: OSLog(subsystem: "com.best.translatz", category: "capture"),
                "OCR recognition failed: %{public}@",
                error.localizedDescription
            )
            return .empty
        }

        let trimmed = recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .empty
        }

        if copyToClipboard {
            clipboardManager.writeToClipboard(trimmed)
            if appSettings.enableClipboardHistory {
                clipboardHistoryStore.addOCRText(trimmed)
            }
        }

        return .text(trimmed)
    }
}
