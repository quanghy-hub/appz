import AppKit
import AppzHotKey
import AppzUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: AppzStatusItem?
    private let settings = SeekSettings()
    private let permissionManager = PermissionManager.shared
    private lazy var smartPasteController = SmartPasteController(permissionManager: permissionManager)
    private var smartPasteSubscription: AnyCancellable?
    private let usage = UsageStore()
    private var folderRootsSubscription: AnyCancellable?
    private lazy var viewModel = SearchViewModel(
        usage: usage,
        folderRootsProvider: { [settings] in settings.folderRoots.folderURLs },
        folderOpenerChecked: SearchDefaults.folderOpenerChecked,
        folderRevealerChecked: SearchDefaults.folderRevealerChecked
    )
    private var panelControllerStorage: SearchPanelController?
    private var panelController: SearchPanelController {
        if let panelControllerStorage {
            return panelControllerStorage
        }
        let controller = SearchPanelController(viewModel: viewModel)
        panelControllerStorage = controller
        return controller
    }

    private lazy var hotKeyController = SeekHotKeyController { [weak self] in self?.panelController.toggle() }
    private lazy var settingsWindowController = SettingsWindowController(
        settings: settings,
        hotKeyController: hotKeyController,
        permissionCoordinator: permissionManager.coordinator
    )

    func applicationDidFinishLaunching(_: Notification) {
        setUpStatusItem()
        // No launch scan here: the app index is built lazily on first panel show.

        permissionManager.onAccessibilityGranted = { [weak self] in
            guard let self else { return }
            smartPasteController.setEnabled(settings.smartPasteEnabled)
        }
        smartPasteSubscription = settings.$smartPasteEnabled.sink { [weak self] enabled in
            self?.smartPasteController.setEnabled(enabled)
        }
        folderRootsSubscription = settings.$folderRoots
            .dropFirst()
            .sink { [weak self] _ in
                self?.viewModel.foldersRootsChanged()
            }

        let registered = hotKeyController.apply(settings.shortcut)
        if !registered || SpotlightConflict.conflicts(with: settings.shortcut) {
            settingsWindowController.show()
        }
    }

    /// Restores the keyboard input source and stops any fd child process when Seek quits
    /// (menu, ⌘Q or any orderly termination), instead of leaving the user on the ABC layout.
    func applicationWillTerminate(_: Notification) {
        panelControllerStorage?.shutdown()
        panelControllerStorage = nil
    }

    private func setUpStatusItem() {
        let item = AppzStatusItem()
        item.setSymbol("magnifyingglass", accessibilityDescription: "Seek")
        item.setMenu(makeMenu())
        statusItem = item
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.minimumWidth = AppzPanelMetrics.statusMenuMinimumWidth

        let showItem = NSMenuItem(title: "Mở Seek", action: #selector(showSearch), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)

        let settingsItem = NSMenuItem(title: "Cài đặt", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let permissionsItem = NSMenuItem(title: "Quyền hệ thống", action: #selector(showPermissions), keyEquivalent: "")
        permissionsItem.target = self
        menu.addItem(permissionsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Thoát Seek", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func showSearch() {
        panelController.show()
    }

    @objc private func showSettings() {
        settingsWindowController.show()
    }

    @objc private func showPermissions() {
        permissionManager.showPermissionsWindow()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
