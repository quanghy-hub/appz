import AppKit
import AppzClipboard
import AppzUI
import SwiftUI

@MainActor
public final class PanelWindowManager {
    public var panel: FlatPanel?
    public var actionPanel: ActionPanel?
    public var clipboardPanel: ClipboardPanel?
    #if DEBUG
        var uiDebugCapturePanel: UIDebugCapturePanel?
    #endif
    public var settingsWindow: NSWindow?
    public weak var panelActions: PanelActions?

    let manager: TranslationManager
    let appSettings: AppSettings
    let permissionManager: PermissionManager
    let panelNotifier: TranslationPanelNotifier

    private var translationPanelAutoHideTask: Task<Void, Never>?
    private var actionPanelAutoHideTask: Task<Void, Never>?
    var translationPanelAutoHideGeneration = 0
    var actionPanelAutoHideGeneration = 0
    private var isTranslationPanelHovered = false
    private var isActionPanelHovered = false
    private var isActionPanelBusy = false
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

    public func showActionPanel(for selection: CapturedSelection) {
        if let settingsWindow, settingsWindow.isVisible {
            settingsWindow.orderOut(nil)
        }

        manager.checkAccessibilityAccess()
        actionPanel?.orderOut(nil)

        let panelSize = NSSize(width: UIConstants.Panel.actionWidth, height: UIConstants.Panel.actionHeight)
        let panelFrame = panelFrameNearMouse(size: panelSize, xOffset: 8, yOffset: 8)

        let actionPanel = ActionPanel(
            contentRect: panelFrame,
            manager: manager,
            selection: selection,
            panelActions: panelActions
        )
        actionPanel.onBusyStateChange = { [weak self] busy in
            self?.setActionPanelBusy(busy)
        }
        actionPanel.onHoverChange = { [weak self] hovering in
            self?.handleActionPanelHoverChanged(hovering)
        }
        actionPanel.onActivity = { [weak self] in
            self?.scheduleActionPanelAutoHide()
        }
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

    public func scheduleActionPanelAutoHide() {
        actionPanelAutoHideTask?.cancel()
        actionPanelAutoHideGeneration += 1
        let generation = actionPanelAutoHideGeneration
        guard !isActionPanelBusy, !isActionPanelHovered else { return }
        let seconds = UIConstants.Timing.actionPanelAutoHide

        actionPanelAutoHideTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            } catch {
                return
            }

            guard !Task.isCancelled else { return }

            await MainActor.run {
                guard self?.actionPanelAutoHideGeneration == generation,
                      self?.isActionPanelBusy != true,
                      self?.isActionPanelHovered != true
                else { return }
                self?.actionPanel?.orderOut(nil)
            }
        }
    }

    /// Pauses the action-panel timer while OCR/translation is running or an error is on screen.
    public func setActionPanelBusy(_ busy: Bool) {
        isActionPanelBusy = busy
        if busy {
            cancelActionPanelAutoHide()
        } else {
            scheduleActionPanelAutoHide()
        }
    }

    /// Pauses the action-panel timer while the pointer is over it (reading an error, aiming at Retry).
    public func handleActionPanelHoverChanged(_ hovering: Bool) {
        isActionPanelHovered = hovering
        if hovering {
            cancelActionPanelAutoHide()
        } else if actionPanel?.isVisible == true {
            scheduleActionPanelAutoHide()
        }
    }

    private func cancelActionPanelAutoHide() {
        actionPanelAutoHideTask?.cancel()
        actionPanelAutoHideTask = nil
        actionPanelAutoHideGeneration += 1
    }

    public func cancelAllAutoHideTasks() {
        translationPanelAutoHideTask?.cancel()
        actionPanelAutoHideTask?.cancel()
    }
}
