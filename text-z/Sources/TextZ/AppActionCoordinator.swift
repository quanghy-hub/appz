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
            captureRegionContent: { await screenCaptureService.captureScreenRegionContent(prefix: "TextZ-Capture") },
            captureWindowContent: { await screenCaptureService.captureWindowContent(prefix: "TextZ-Capture") },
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
    /// Single-flight guard: overlapping selection captures coalesce onto this task so a
    /// second capture can never pause/resume monitoring in the middle of a borrow.
    private var inFlightSelectionCapture: Task<CapturedSelection?, Never>?

    init(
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

    @discardableResult
    func runSelectionTranslate() -> Task<Void, Never> {
        Task {
            let selection = await captureSelectionWithClipboardPause()

            if let selection,
               case let .text(selectedText) = selection.kind,
               !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                self.windowManager.showTranslation(selectedText)
            } else {
                self.windowManager.showPanelNearMouse()
            }
        }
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
            guard !query.isEmpty,
                  let url = SearchURLBuilder.googleSearchURL(for: query)
            else {
                dependencies.beep()
                return
            }

            dependencies.openURL(url)
        }
    }

    func startScreenRecording() {
        Task { @MainActor in
            windowManager.clipboardPanel?.orderOut(nil)
            windowManager.settingsWindow?.orderOut(nil)

            let result = await ScreenRecordingService.shared.startRecording(
                settings: ScreenRecordingSettings.shared
            )

            switch result {
            case .saved, .cancelled:
                break
            case .alreadyRecording, .invalidOutputDirectory:
                NSSound.beep()
            case .permissionDenied:
                // Thiếu quyền thì mở thẳng cửa sổ quyền thay vì beep mù như trước.
                PermissionWindowController.shared.show()
            case let .failed(message):
                DebugLog.write("[recording] failed: \(message)")
                NSSound.beep()
            }
        }
    }

    @discardableResult
    func runClipzCapture() -> Task<Void, Never> {
        runClipzImageCapture(dependencies.captureRegionContent)
    }

    @discardableResult
    func runClipzWindowCapture() -> Task<Void, Never> {
        runClipzImageCapture(dependencies.captureWindowContent)
    }

    @discardableResult
    private func runClipzImageCapture(
        _ capture: @escaping @Sendable () async -> (image: NSImage, data: Data?)?
    ) -> Task<Void, Never> {
        Task {
            windowManager.clipboardPanel?.orderOut(nil)

            guard let capture = await capture() else {
                return
            }

            let content = ClipboardContent.image(capture.image, capture.data)
            clipboardManager.writeToClipboard(content)
            if appSettings.enableClipboardHistory {
                clipboardHistoryStore.add(content)
            }
        }
    }

    @discardableResult
    func runClipzOCR() -> Task<Void, Never> {
        Task {
            windowManager.clipboardPanel?.orderOut(nil)

            let result = await recognizeRegionText(copyToClipboard: true)
            if case .empty = result {
                dependencies.beep()
            }
        }
    }

    private func captureSelectionWithClipboardPause() async -> CapturedSelection? {
        if let inFlightSelectionCapture {
            return await inFlightSelectionCapture.value
        }
        let token = clipboardManager.pauseMonitoringForCapture()
        let task = Task<CapturedSelection?, Never> {
            await self.dependencies.captureSelection()
        }
        inFlightSelectionCapture = task
        let result = await task.value
        inFlightSelectionCapture = nil
        clipboardManager.resumeMonitoring(after: token, canResume: appSettings.enableClipboardHistory)
        return result
    }

    func recognizeRegionText(copyToClipboard: Bool) async -> RegionOCRResult {
        guard let image = await dependencies.captureRegionImage() else {
            return .cancelled
        }

        let recognizedText: String
        do {
            recognizedText = try await dependencies.recognizeText(image)
        } catch {
            os_log(
                .error,
                log: OSLog(subsystem: "com.best.textz", category: "capture"),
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
