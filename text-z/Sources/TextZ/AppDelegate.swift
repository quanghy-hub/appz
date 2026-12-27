import AppKit
import AppzClipboard
import AppzFoundation
import AppzHotKey
import AppzUI
import Combine
import os.log

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var statusItem: AppzStatusItem?
    var cancellables: Set<AnyCancellable> = []
    var clipzPasteTargetProcessIdentifier: pid_t?
    var hasCleanedUpOnTerminate = false
    /// Set in `applicationWillFinishLaunching` and cleared after `setupFloatingPanel` so
    /// cold-launch `textz://` URLs wait for the panel without breaking unit tests that
    /// invoke `application(_:open:)` directly on a fresh `AppDelegate`.
    private var isAwaitingLaunchCompletion = false
    private var pendingLaunchURLs: [URL] = []

    // Settings & management
    var manager = TranslationManager()
    var appSettings = AppSettings()
    var clipboardManager = ClipboardManager()
    var clipboardLinkToastController = ClipboardLinkToastController()
    var clipboardHistoryStore: ClipboardHistoryStore!
    var hotKeyCoordinator = AppHotKeyCoordinator.shared
    var frontAppTracker = AppzFrontmostAppTracker()
    var actionCoordinator: AppActionCoordinator!
    var userDefaults: UserDefaults = .standard
    var hotKeyRegistrar: AppHotKeyRegistrar = AppzGlobalHotKeyManager.shared
    var terminateHandler: () -> Void = { NSApp.terminate(nil) }
    var notificationCenter: NotificationCenter = .default

    /// Window manager handles panel setup and display
    lazy var windowManager: PanelWindowManager = {
        let windowManager = PanelWindowManager(manager: manager, appSettings: appSettings)
        windowManager.panelActions = self
        return windowManager
    }()

    /// Opt-in dictation (off by default); owned here, inert until enabled in Settings.
    lazy var dictationModule = DictationModule()

    /// Text-field pill (on by default); created lazily on first use so a
    /// disabled launch never builds the panel or its AX observer.
    private var textFieldPillControllerStorage: TextFieldPillController?
    var textFieldPillController: TextFieldPillController {
        if let textFieldPillControllerStorage {
            return textFieldPillControllerStorage
        }
        let controller = TextFieldPillController(
            showClipboard: { [weak self] in self?.showClipboardHistoryPanel() },
            toggleDictation: { [weak self] in self?.dictationModule.toggle() },
            pasteNewest: { [weak self] in self?.pasteNewestClipboardItem() },
            blockedBundleIDs: { [weak self] in self?.appSettings.textFieldPillBlockedBundleIDs ?? [] }
        )
        textFieldPillControllerStorage = controller
        return controller
    }

    func applicationWillFinishLaunching(_: Notification) {
        isAwaitingLaunchCompletion = true
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(event:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationDidFinishLaunching(_: Notification) {
        // 1. Set up the menu bar status item
        clipboardHistoryStore = ClipboardHistoryStore(limit: Int(appSettings.clipboardHistoryLimit))
        setupStatusItem()

        // 2. Set up the floating flat panel
        windowManager.setupFloatingPanel(delegate: self)
        actionCoordinator = AppActionCoordinator(
            appSettings: appSettings,
            clipboardManager: clipboardManager,
            clipboardHistoryStore: clipboardHistoryStore,
            windowManager: windowManager,
            dependencies: .appLive
        )

        // 3. Monitor the clipboard
        setupClipboardMonitoring()

        // 4. Register global shortcuts.
        setupGlobalHotkey()
        windowManager.dictationModule = dictationModule
        dictationModule.start()
        setupTextFieldPill()
        setupDictationMenuRefresh()
        setupSettingsObservers()
        setupPanelNotifications()
        ClipboardPanel.onRequestTranslation = { [weak self] text in
            self?.windowManager.showTranslation(text)
        }
        setupWorkspaceObservers()

        // Hide the Dock icon because this is a background menu bar app.
        NSApp.setActivationPolicy(.accessory)
        isAwaitingLaunchCompletion = false
        if !pendingLaunchURLs.isEmpty {
            let urls = pendingLaunchURLs
            pendingLaunchURLs.removeAll()
            application(NSApp, open: urls)
        }
    }

    /// Starts the text-field pill when enabled; flipping the setting
    /// starts/stops it live (stop tears down the AX observer entirely).
    private func setupTextFieldPill() {
        if appSettings.enableTextFieldPill {
            textFieldPillController.start()
        }
        appSettings.$enableTextFieldPill
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                guard let self else { return }
                if enabled {
                    textFieldPillController.start()
                } else {
                    textFieldPillControllerStorage?.stop()
                }
            }
            .store(in: &cancellables)
        // Pill dictate button reflects recording state (.idle → normal tint).
        dictationModule.sinkState { [weak self] state in
            self?.textFieldPillControllerStorage?.setDictationActive(state != .idle)
        }
        .store(in: &cancellables)
    }

    func setupWorkspaceObservers() {
        // Nhớ app ngoài gần nhất để Clipz dán vào đúng app đó.
        frontAppTracker.onChange = { [weak self] app in
            self?.clipzPasteTargetProcessIdentifier = app.processIdentifier
        }
        frontAppTracker.start()
    }

    func setupStatusItem() {
        let item = AppzStatusItem(length: NSStatusItem.variableLength)
        if let image = NSImage(named: "MenuBarIcon") {
            image.isTemplate = true
            item.setImage(image)
            item.button?.toolTip = "TextZ"
            item.button?.setAccessibilityLabel("TextZ")
        } else if #available(macOS 13.0, *) {
            item.setSymbol("character.book.closed.fill", accessibilityDescription: "TextZ", fallback: "book.fill")
        } else {
            item.setSymbol("book.fill", accessibilityDescription: "TextZ")
        }
        item.setMenu(createMenu())
        statusItem = item
    }

    /// The Dictation menu item only exists while dictation is enabled (opt-in
    /// via Settings or `toggleDictation()`), so rebuild the status-item menu
    /// whenever `enabled` flips.
    private func setupDictationMenuRefresh() {
        dictationModule.preferences.$enabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                statusItem?.setMenu(createMenu())
            }
            .store(in: &cancellables)
    }

    func createMenu() -> NSMenu {
        // Dictation is opt-in: the recording toggle joins the menu only once
        // enabled (Settings/`toggleDictation()` enable it; see
        // `setupDictationMenuRefresh()`), keeping the disabled menu unchanged.
        let toggleDictation: (() -> Void)? = dictationModule.preferences.enabled
            ? { [weak self] in self?.dictationModule.toggle() }
            : nil
        #if DEBUG
            let actions = AppMenuActions(
                translate: #selector(handleMenuTranslate),
                clipboardHistory: #selector(handleMenuClipboardHistory),
                toggleDictation: toggleDictation,
                uiDebugCapture: #selector(handleMenuUIDebugCapture),
                recordWindow: #selector(handleMenuRecordWindow),
                permissions: #selector(showPermissions),
                settings: #selector(showSettings),
                quit: #selector(quitApp)
            )
        #else
            let actions = AppMenuActions(
                translate: #selector(handleMenuTranslate),
                clipboardHistory: #selector(handleMenuClipboardHistory),
                toggleDictation: toggleDictation,
                recordWindow: #selector(handleMenuRecordWindow),
                permissions: #selector(showPermissions),
                settings: #selector(showSettings),
                quit: #selector(quitApp)
            )
        #endif
        return AppMenuBuilder.makeMenu(target: self, actions: actions)
    }

    /// Save the panel size when the user resizes it.
    func windowDidResize(_: Notification) {
        guard let panel = windowManager.panel else { return }
        userDefaults.set(Double(panel.frame.width), forKey: "panelWidth")
        userDefaults.set(Double(panel.frame.height), forKey: "panelHeight")
    }

    func setupClipboardMonitoring() {
        clipboardManager.isEnabled = { [settings = appSettings] in settings.enableClipboardHistory }
        clipboardManager.shouldIgnoreConcealedItems = { [settings = appSettings] in settings.ignoreConcealedClipboardItems }
        clipboardManager.onNewItem = { [weak self] content in
            guard let self,
                  appSettings.enableClipboardHistory
            else {
                return
            }

            clipboardHistoryStore.add(content)
            clipboardLinkToastController.handleClipboardChange(content)
        }

        // Only poll the pasteboard while history is enabled; flipping the
        // setting starts/stops monitoring live (start resets changeCount).
        if appSettings.enableClipboardHistory {
            clipboardManager.startMonitoring()
        }
        appSettings.$enableClipboardHistory
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                guard let self else { return }
                if enabled {
                    clipboardManager.startMonitoring()
                } else {
                    clipboardManager.stopMonitoring()
                }
            }
            .store(in: &cancellables)
    }

    private func setupSettingsObservers() {
        appSettings.objectWillChange
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.setupGlobalHotkey()
                }
            }
            .store(in: &cancellables)

        appSettings.$clipboardHistoryLimit
            .removeDuplicates()
            .dropFirst()
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { [weak self] limit in
                self?.clipboardHistoryStore.updateLimit(Int(limit))
            }
            .store(in: &cancellables)

        notificationCenter.publisher(for: NSApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.appSettings.refreshLaunchAtLogin()
            }
            .store(in: &cancellables)

        ScreenRecordingSettings.shared.objectWillChange
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.setupGlobalHotkey()
                }
            }
            .store(in: &cancellables)

        Publishers.CombineLatest(dictationModule.preferences.$enabled, dictationModule.preferences.$hotkey)
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _ in
                self?.setupGlobalHotkey()
            }
            .store(in: &cancellables)
    }
}

extension AppDelegate {
    private var dictationHotKeyConflicts: [(name: String, shortcut: AppzShortcut)] {
        guard dictationModule.preferences.enabled, let hotkey = dictationModule.preferences.hotkey else {
            return []
        }
        return [("Dictation", hotkey)]
    }

    func setupGlobalHotkey() {
        #if DEBUG
            let actions = AppHotKeyActions(
                selectionTranslate: { [weak self] in _ = self?.actionCoordinator.runSelectionTranslate() },
                searchSelection: { [weak self] in _ = self?.actionCoordinator.runSearchSelection() },
                hoverTranslate: { [weak self] in _ = self?.actionCoordinator.runHoverTranslate() },
                showClipz: { [weak self] in self?.showClipboardHistoryPanel() },
                clipzCapture: { [weak self] in _ = self?.actionCoordinator.runClipzCapture() },
                clipzWindowCapture: { [weak self] in _ = self?.actionCoordinator.runClipzWindowCapture() },
                clipzOCR: { [weak self] in _ = self?.actionCoordinator.runClipzOCR() },
                uiDebugCapture: { [weak self] in self?.startUIDebugCapture(source: .region) },
                uiDebugWindowCapture: { [weak self] in self?.startUIDebugCapture(source: .window) },
                screenRecordWindow: { [weak self] in self?.actionCoordinator.startScreenRecording() }
            )
        #else
            let actions = AppHotKeyActions(
                selectionTranslate: { [weak self] in _ = self?.actionCoordinator.runSelectionTranslate() },
                searchSelection: { [weak self] in _ = self?.actionCoordinator.runSearchSelection() },
                hoverTranslate: { [weak self] in _ = self?.actionCoordinator.runHoverTranslate() },
                showClipz: { [weak self] in self?.showClipboardHistoryPanel() },
                clipzCapture: { [weak self] in _ = self?.actionCoordinator.runClipzCapture() },
                clipzWindowCapture: { [weak self] in _ = self?.actionCoordinator.runClipzWindowCapture() },
                clipzOCR: { [weak self] in _ = self?.actionCoordinator.runClipzOCR() },
                screenRecordWindow: { [weak self] in self?.actionCoordinator.startScreenRecording() }
            )
        #endif
        hotKeyCoordinator.registerAll(
            appSettings: appSettings,
            screenRecordingSettings: .shared,
            actions: actions,
            reservedShortcuts: dictationHotKeyConflicts
        )
    }

    func setupPanelNotifications() {
        notificationCenter.addObserver(
            self,
            selector: #selector(handleTranslationRequest(_:)),
            name: .requestTranslationNotification,
            object: nil
        )
        notificationCenter.addObserver(
            self,
            selector: #selector(handleTranslationPanelHoverChanged(_:)),
            name: .translationPanelHoverChanged,
            object: nil
        )
    }

    @objc func handleTranslationRequest(_ notification: Notification) {
        guard let text = notification.userInfo?["text"] as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return
        }

        windowManager.showTranslation(text)
    }

    @objc func handleTranslationPanelHoverChanged(_ notification: Notification) {
        let isHovering = notification.userInfo?["isHovering"] as? Bool ?? false
        windowManager.handleTranslationPanelHoverChanged(isHovering)
    }

    @objc func handleMenuTranslate() {
        _ = actionCoordinator.runSelectionTranslate()
    }

    @objc func handleMenuClipboardHistory() {
        showClipboardHistoryPanel()
    }
}

extension AppDelegate {
    private func pasteNewestClipboardItem() {
        guard let store: ClipboardHistoryStore = clipboardHistoryStore,
              let item = store.items.max(by: { ($0.lastUsedAt ?? $0.createdAt) < ($1.lastUsedAt ?? $1.createdAt) }),
              let target = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              target != ProcessInfo.processInfo.processIdentifier
        else { return }
        store.copy(item, using: clipboardManager)
        SelectionManager.pasteClipboard(into: target)
        store.markUsed(item)
        DebugLog.writePill("[pill] paste-newest done target=\(target)")
    }

    func showClipboardHistoryPanel() {
        windowManager.showClipboardHistoryPanel(
            store: clipboardHistoryStore,
            clipboardManager: clipboardManager,
            pasteTargetProcessIdentifier: clipzPasteTargetProcessIdentifier
        )
    }

    #if DEBUG
        @objc func handleMenuUIDebugCapture() {
            windowManager.showUIDebugCapturePanel(
                store: clipboardHistoryStore,
                clipboardManager: clipboardManager
            )
        }

        func startUIDebugCapture(source: UIDebugCaptureSource) {
            windowManager.startUIDebugCapture(
                store: clipboardHistoryStore,
                clipboardManager: clipboardManager,
                source: source
            )
        }
    #endif

    @objc func handleMenuRecordWindow() {
        actionCoordinator.startScreenRecording()
    }

    @objc func showPermissions() {
        PermissionWindowController.shared.show()
    }

    @objc func showSettings() {
        windowManager.showSettings()
    }

    func application(_: NSApplication, open urls: [URL]) {
        guard !isAwaitingLaunchCompletion else {
            pendingLaunchURLs.append(contentsOf: urls)
            return
        }
        for url in urls {
            guard url.scheme?.lowercased() == "textz", let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let queryItems = components.queryItems,
                  let textItem = queryItems.first(where: { $0.name == "text" }),
                  let text = textItem.value,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                continue
            }

            windowManager.showTranslation(text)
        }
    }

    @objc func handleGetURLEvent(event: NSAppleEventDescriptor?, withReplyEvent _: NSAppleEventDescriptor?) {
        guard let event else { return }
        if let urlString = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
           let url = URL(string: urlString)
        {
            application(NSApp, open: [url])
        }
    }

    @objc func quitApp() {
        applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        terminateHandler()
    }

    func applicationWillTerminate(_: Notification) {
        guard !hasCleanedUpOnTerminate else { return }
        hasCleanedUpOnTerminate = true

        clipboardHistoryStore?.drainPendingWrites()
        clipboardManager.stopMonitoring()
        if let clipboardPanel = windowManager.clipboardPanel {
            userDefaults.set(Double(clipboardPanel.frame.width), forKey: "clipboardPanelWidth")
            userDefaults.set(Double(clipboardPanel.frame.height), forKey: "clipboardPanelHeight")
        }
        windowManager.cancelAllAutoHideTasks()
        clipboardLinkToastController.hide()
        dictationModule.shutdown()
        textFieldPillControllerStorage?.stop()
        hotKeyRegistrar.unregisterAll()
        cancellables.removeAll()
        // Ngừng nhận yêu cầu dịch trong lúc app đang thoát.
        notificationCenter.removeObserver(self)
        frontAppTracker.stop()
        // Flush log cuối cùng, sau khi mọi thành phần đã dừng để không mất dòng log lúc thoát.
        DebugLog.flushSync()
    }

    func applicationSupportsSecureRestorableState(_: NSApplication) -> Bool {
        true
    }
}

extension AppDelegate: PanelActions {}

@MainActor
extension AppActionCoordinatorDependencies {
    /// Live providers wired at the app root: the shared screen-capture service and the OCR engine.
    static let appLive = AppActionCoordinatorDependencies.makeLive(
        screenCaptureService: .shared,
        recognizeText: { image in try await OCRManager.recognizeText(in: image) }
    )
}
