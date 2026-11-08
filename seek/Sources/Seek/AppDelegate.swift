import AppKit
import AppzHotKey
import Combine
import Foundation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let settings = SeekSettings()
    private let permissionManager = PermissionManager.shared
    private lazy var smartPasteController = SmartPasteController(permissionManager: permissionManager)
    private var smartPasteSubscription: AnyCancellable?
    private let usage = UsageStore()
    private var folderRootsSubscription: AnyCancellable?
    private lazy var viewModel: SearchViewModel = {
        let s = self.settings
        return SearchViewModel(
            usage: self.usage,
            folderRootsProvider: { [weak s] in
                (s?.folderRoots ?? []).map { URL(fileURLWithPath: $0, isDirectory: true) }
            }
        )
    }()

    private lazy var panelController = SearchPanelController(viewModel: viewModel)
    private lazy var hotKeyController = SeekHotKeyController { [weak self] in self?.panelController.toggle() }
    private lazy var settingsWindowController = SettingsWindowController(
        settings: settings,
        hotKeyController: hotKeyController,
        permissionCoordinator: permissionManager.coordinator
    )

    func applicationDidFinishLaunching(_: Notification) {
        setUpStatusItem()
        viewModel.refreshIndex()

        permissionManager.onAccessibilityGranted = { [weak self] in
            guard let self else { return }
            smartPasteController.setEnabled(settings.smartPasteEnabled)
        }
        smartPasteSubscription = settings.$smartPasteEnabled.sink { [weak self] enabled in
            self?.smartPasteController.setEnabled(enabled)
        }

        folderRootsSubscription = settings.$folderRoots
            .dropFirst()
            .sink { [weak self] _ in self?.viewModel.foldersRootsChanged() }

        let registered = hotKeyController.apply(settings.shortcut)
        if !registered || SpotlightConflict.conflicts(with: settings.shortcut) {
            settingsWindowController.show()
        }
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Seek")
        image?.isTemplate = true
        item.button?.image = image
        item.menu = makeMenu()
        statusItem = item
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()

        let showItem = NSMenuItem(title: "Mở Seek", action: #selector(showSearch), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)

        let settingsItem = NSMenuItem(title: "Cài đặt…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let permissionsItem = NSMenuItem(title: "Quyền hệ thống…", action: #selector(showPermissions), keyEquivalent: "")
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
