import AppKit
import AppzClipboard
import AppzUI
import SwiftUI

@MainActor
public final class PanelWindowManager {
    public var panel: FlatPanel?
    public var actionPanel: ActionPanel?
    public var clipboardPanel: ClipboardPanel?
    var uiDebugCapturePanel: UIDebugCapturePanel?
    public var settingsWindow: NSWindow?
    public weak var panelActions: PanelActions?

    let manager: TranslationManager
    let appSettings: AppSettings

    private var translationPanelAutoHideTask: Task<Void, Never>?
    private var actionPanelAutoHideTask: Task<Void, Never>?
    var translationPanelAutoHideGeneration = 0
    var actionPanelAutoHideGeneration = 0
    private var isTranslationPanelHovered = false
    var clipboardPanelToggleState = ClipboardPanelToggleState()

    public init(manager: TranslationManager, appSettings: AppSettings) {
        self.manager = manager
        self.appSettings = appSettings
    }

    public func setupFloatingPanel(delegate: NSWindowDelegate) {
        let savedWidth = UserDefaults.standard.double(forKey: "panelWidth")
        let savedHeight = UserDefaults.standard.double(forKey: "panelHeight")
        let width = savedWidth > 0 ? CGFloat(savedWidth) : UIConstants.Panel.minWidth
        let height = savedHeight > 0 ? CGFloat(savedHeight) : UIConstants.Panel.minHeight

        let contentRect = NSRect(x: 0, y: 0, width: width, height: height)
        panel = FlatPanel(contentRect: contentRect, manager: manager, appSettings: appSettings)
        panel?.delegate = delegate
    }

    public func handleTranslationPanelHoverChanged(_ isHovering: Bool) {
        isTranslationPanelHovered = isHovering

        if isHovering {
            translationPanelAutoHideGeneration += 1
            translationPanelAutoHideTask?.cancel()
            translationPanelAutoHideTask = nil
        } else if panel?.isVisible == true {
            scheduleTranslationPanelAutoHide()
        }
    }

    public func showPanelNearMouse() {
        guard let panel else { return }

        actionPanel?.orderOut(nil)

        if let settingsWindow, settingsWindow.isVisible {
            settingsWindow.orderOut(nil)
        }

        manager.checkAccessibilityAccess()

        if panel.isVisible {
            panel.startOutsideClickDismissal()
            scheduleTranslationPanelAutoHide()
            return
        }

        let panelSize = panel.frame.size
        let panelFrame = panelFrameNearMouse(size: panelSize, xOffset: 10, yOffset: 10)

        panel.setFrame(panelFrame, display: true)
        panel.makeKeyAndOrderFront(nil)
        panel.startOutsideClickDismissal()
        scheduleTranslationPanelAutoHide()
    }

    public func showTranslation(_ text: String) {
        if let panel, panel.isVisible {
            scheduleTranslationPanelAutoHide()
        } else {
            showPanelNearMouse()
        }
        TranslationPanelNotifier.shared.trigger(text)
    }

    public func showUIDebugCapturePanel(
        store: ClipboardHistoryStore,
        clipboardManager: ClipboardManager,
        capturedImage: NSImage? = nil
    ) {
        if let uiDebugCapturePanel, uiDebugCapturePanel.isVisible {
            uiDebugCapturePanel.orderOut(nil)
        }

        actionPanel?.orderOut(nil)
        clipboardPanel?.orderOut(nil)

        let savedWidth = UserDefaults.standard.double(forKey: "uiDebugCapturePanelWidth")
        let savedHeight = UserDefaults.standard.double(forKey: "uiDebugCapturePanelHeight")
        let width = savedWidth > 0 ? CGFloat(savedWidth) : UIConstants.Panel.debugWidth
        let height = savedHeight > 0 ? CGFloat(savedHeight) : UIConstants.Panel.debugHeight
        let panelFrame = panelFrameNearMouse(size: NSSize(width: width, height: height), xOffset: 14, yOffset: 14)

        let panel = UIDebugCapturePanel(
            contentRect: panelFrame,
            store: store,
            clipboardManager: clipboardManager,
            capturedImage: capturedImage
        )
        uiDebugCapturePanel = panel
        panel.setFrame(panelFrame, display: true)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activateApp()
    }

    public func startUIDebugCapture(
        store: ClipboardHistoryStore,
        clipboardManager: ClipboardManager,
        source: UIDebugCaptureSource = .region
    ) {
        let wasPanelVisible = uiDebugCapturePanel?.isVisible == true

        actionPanel?.orderOut(nil)
        clipboardPanel?.orderOut(nil)
        settingsWindow?.orderOut(nil)
        uiDebugCapturePanel?.orderOut(nil)

        Task {
            try? await Task.sleep(nanoseconds: 120_000_000)

            let capture = await source.captureContent()

            await MainActor.run {
                if let capture {
                    self.showUIDebugCapturePanel(
                        store: store,
                        clipboardManager: clipboardManager,
                        capturedImage: capture.image
                    )
                } else {
                    NSSound.beep()
                    if wasPanelVisible {
                        self.uiDebugCapturePanel?.makeKeyAndOrderFront(nil)
                        NSApp.activateApp()
                    }
                }
            }
        }
    }

    public func showActionPanel(for selection: CapturedSelection) {
        if let settingsWindow, settingsWindow.isVisible {
            settingsWindow.orderOut(nil)
        }

        manager.checkAccessibilityAccess()
        actionPanel?.orderOut(nil)

        let panelSize = NSSize(width: 166, height: 48)
        let panelFrame = panelFrameNearMouse(size: panelSize, xOffset: 8, yOffset: 8)

        let actionPanel = ActionPanel(
            contentRect: panelFrame,
            manager: manager,
            selection: selection,
            panelActions: panelActions
        )
        self.actionPanel = actionPanel
        actionPanel.setFrame(panelFrame, display: true)
        actionPanel.makeKeyAndOrderFront(nil)
        scheduleActionPanelAutoHide()
    }

    public func showSettings() {
        if settingsWindow == nil {
            let settingsView = SettingsView(manager: manager, appSettings: appSettings)
            let hostingController = NSHostingController(rootView: settingsView)

            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = L10n.string("settings.windowTitle")
            window.contentViewController = hostingController
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }

        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activateApp()
    }

    public func panelFrameNearMouse(size: NSSize, xOffset: CGFloat, yOffset: CGFloat) -> NSRect {
        PanelFrameClamping.panelFrameNearMouse(
            size: size,
            xOffset: xOffset,
            yOffset: yOffset,
            fallbackSize: NSSize(width: UIConstants.Panel.defaultFallbackWidth, height: UIConstants.Panel.defaultFallbackHeight)
        )
    }

    public func scheduleTranslationPanelAutoHide() {
        translationPanelAutoHideTask?.cancel()
        translationPanelAutoHideGeneration += 1
        let generation = translationPanelAutoHideGeneration
        let seconds = appSettings.translationPanelAutoHideSeconds
        guard seconds > 0, !isTranslationPanelHovered else { return }

        translationPanelAutoHideTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            } catch {
                return
            }

            guard !Task.isCancelled else { return }

            await MainActor.run {
                guard self?.translationPanelAutoHideGeneration == generation, self?.isTranslationPanelHovered != true else { return }
                self?.isTranslationPanelHovered = false
                self?.panel?.orderOut(nil)
            }
        }
    }

    public func scheduleActionPanelAutoHide() {
        actionPanelAutoHideTask?.cancel()
        actionPanelAutoHideGeneration += 1
        let generation = actionPanelAutoHideGeneration
        let seconds = 8.0

        actionPanelAutoHideTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            } catch {
                return
            }

            guard !Task.isCancelled else { return }

            await MainActor.run {
                guard self?.actionPanelAutoHideGeneration == generation else { return }
                self?.actionPanel?.orderOut(nil)
            }
        }
    }

    public func cancelAllAutoHideTasks() {
        translationPanelAutoHideTask?.cancel()
        actionPanelAutoHideTask?.cancel()
    }
}
