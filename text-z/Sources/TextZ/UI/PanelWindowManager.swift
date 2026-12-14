import AppKit
import AppzClipboard
import AppzUI
import SwiftUI

@MainActor
public final class PanelWindowManager {
    public var panel: FlatPanel?
    public var clipboardPanel: ClipboardPanel?
    #if DEBUG
        var uiDebugCapturePanel: UIDebugCapturePanel?
    #endif
    public var settingsWindow: NSWindow?
    public weak var panelActions: PanelActions?
    /// Set by `AppDelegate` so Settings can reach the opt-in dictation module.
    var dictationModule: DictationModule?

    let manager: TranslationManager
    let appSettings: AppSettings
    let permissionManager: PermissionManager
    let panelNotifier: TranslationPanelNotifier

    private var translationPanelAutoHideTask: Task<Void, Never>?
    var translationPanelAutoHideGeneration = 0
    private var isTranslationPanelHovered = false
    var clipboardPanelToggleState = ClipboardPanelToggleState()

    init(
        manager: TranslationManager,
        appSettings: AppSettings,
        permissionManager: PermissionManager = .shared,
        panelNotifier: TranslationPanelNotifier = .shared
    ) {
        self.manager = manager
        self.appSettings = appSettings
        self.permissionManager = permissionManager
        self.panelNotifier = panelNotifier
    }

    public func setupFloatingPanel(delegate: NSWindowDelegate) {
        let savedWidth = UserDefaults.standard.double(forKey: "panelWidth")
        let savedHeight = UserDefaults.standard.double(forKey: "panelHeight")
        let width = savedWidth > 0 ? CGFloat(savedWidth) : UIConstants.Panel.minWidth
        let height = savedHeight > 0 ? CGFloat(savedHeight) : UIConstants.Panel.minHeight

        let contentRect = NSRect(x: 0, y: 0, width: width, height: height)
        panel = FlatPanel(
            contentRect: contentRect,
            manager: manager,
            appSettings: appSettings,
            permissionManager: permissionManager,
            panelNotifier: panelNotifier
        )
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
        panelNotifier.trigger(text)
    }

    #if DEBUG
        public func showUIDebugCapturePanel(
            store: ClipboardHistoryStore,
            clipboardManager: ClipboardManager,
            capturedImage: NSImage? = nil
        ) {
            if let uiDebugCapturePanel, uiDebugCapturePanel.isVisible {
                uiDebugCapturePanel.orderOut(nil)
            }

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

            clipboardPanel?.orderOut(nil)
            settingsWindow?.orderOut(nil)
            uiDebugCapturePanel?.orderOut(nil)

            Task {
                try? await Task.sleep(nanoseconds: UIConstants.Timing.capturePrep)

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

    #endif

    public func showSettings() {
        if settingsWindow == nil {
            let settingsView = SettingsView(manager: manager, appSettings: appSettings, dictationModule: dictationModule)
            let hostingController = NSHostingController(rootView: settingsView)

            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: UIConstants.Panel.settingsWidth, height: UIConstants.Panel.settingsHeight),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.minSize = NSSize(
                width: AppzPanelMetrics.standardSettingsMinWidth,
                height: AppzPanelMetrics.standardSettingsMinHeight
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

    public func cancelAllAutoHideTasks() {
        translationPanelAutoHideTask?.cancel()
    }
}
