import AppzFoundation
import AppzHotKey
import Combine
import Foundation
import os.log

/// Result of `addFolderRoot(_:)`.
enum FolderRootChange: Equatable {
    case added
    case duplicate
    case notADirectory
    /// The new folder is a subdirectory of an existing root.
    case coveredByExisting(String)
    /// The new folder contains existing roots which were removed.
    case replacedChildren([String])
}

@MainActor
final class SeekSettings: ObservableObject {
    static let defaultShortcut = AppzShortcut(modifiers: [.option], keyCode: 49, keyLabel: "Space")

    private static let shortcutKey = "seek.shortcut"
    private static let smartPasteKey = "seek.smartPaste"
    private static let folderRootsKey = "seek.folderRoots"

    private let defaults: UserDefaults
    /// Injectable encoder — replace in tests to simulate encode failures.
    var encode: (AppzShortcut) throws -> Data = { try JSONEncoder().encode($0) }

    private static let logger = Logger(subsystem: "seek", category: "SeekSettings")

    // Manual publisher to control exactly when change events are emitted.
    @Published private var _shortcut: AppzShortcut?
    var shortcut: AppzShortcut? {
        get { _shortcut }
        set { applyShortcut(newValue) }
    }

    @Published var smartPasteEnabled: Bool {
        didSet { defaults.set(smartPasteEnabled, forKey: Self.smartPasteKey) }
    }

    @Published private(set) var folderRoots: [String]
    /// Last launch-at-login registration error, shown next to the toggle instead of snapping silently.
    @Published private(set) var launchAtLoginError: String?

    /// Mirrors the real `SMAppService` status rather than an optimistic local flag.
    var launchAtLogin: Bool {
        LaunchAtLoginManager.shared.isEnabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLoginManager.shared.setEnabled(enabled)
            launchAtLoginError = nil
        } catch {
            Self.logger.error("SeekSettings: launch at login failed: \(error, privacy: .public)")
            launchAtLoginError = error.localizedDescription
        }
        objectWillChange.send()
    }

    func refreshLaunchAtLogin() {
        LaunchAtLoginManager.shared.refresh()
        objectWillChange.send()
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        _shortcut = Self.loadShortcut(from: defaults)
        smartPasteEnabled = defaults.object(forKey: Self.smartPasteKey) as? Bool ?? true
        folderRoots = Self.loadFolderRoots(from: defaults)
    }

    // MARK: - Folder Roots

    /// Default folder roots: ~/data, ~/repo, ~/Desktop, ~/Documents, ~/Downloads.
    /// All five are returned regardless of whether they exist on disk.
    static func defaultFolderRoots(home: String) -> [String] {
        ["data", "repo", "Desktop", "Documents", "Downloads"]
            .map { home + "/" + $0 }
    }

    @discardableResult
    func addFolderRoot(_ url: URL) -> FolderRootChange {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            return .notADirectory
        }
        let path = url.standardized.path
        if folderRoots.contains(path) {
            return .duplicate
        }

        // Check if covered by an existing root
        for existing in folderRoots {
            if path.hasPrefix(existing + "/") || path == existing {
                return .coveredByExisting(existing)
            }
        }

        // Check if the new folder contains existing roots (remove them)
        let children = folderRoots.filter { $0.hasPrefix(path + "/") || $0 == path }
        if !children.isEmpty {
            folderRoots.removeAll { children.contains($0) }
            folderRoots.append(path)
            persistFolderRoots()
            return .replacedChildren(children)
        }

        folderRoots.append(path)
        persistFolderRoots()
        return .added
    }

    func removeFolderRoot(_ path: String) {
        folderRoots.removeAll { $0 == path }
        persistFolderRoots()
    }

    func resetFolderRoots() {
        folderRoots = Self.defaultFolderRoots(home: NSHomeDirectory())
        persistFolderRoots()
    }

    private func persistFolderRoots() {
        guard let data = try? JSONEncoder().encode(folderRoots) else { return }
        defaults.set(data, forKey: Self.folderRootsKey)
    }

    private static func loadFolderRoots(from defaults: UserDefaults) -> [String] {
        // Key absent → use defaults
        guard let data = defaults.data(forKey: folderRootsKey) else {
            return defaultFolderRoots(home: NSHomeDirectory())
        }
        // Key present but invalid JSON → use defaults
        guard let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return defaultFolderRoots(home: NSHomeDirectory())
        }
        // Explicit empty list (or any valid array) is honoured as-is
        return decoded
    }

    private func applyShortcut(_ newValue: AppzShortcut?) {
        guard let newValue else {
            defaults.set(Data(), forKey: Self.shortcutKey)
            _shortcut = nil
            return
        }
        do {
            let data = try encode(newValue)
            defaults.set(data, forKey: Self.shortcutKey)
            _shortcut = newValue
        } catch {
            Self.logger.error("SeekSettings: failed to encode shortcut: \(error, privacy: .public)")
            // Do NOT update _shortcut — keep in-memory state consistent with what was persisted.
        }
    }

    private static func loadShortcut(from defaults: UserDefaults) -> AppzShortcut? {
        guard let data = defaults.data(forKey: shortcutKey) else { return defaultShortcut }
        if data.isEmpty {
            return nil
        }
        return (try? JSONDecoder().decode(AppzShortcut.self, from: data)) ?? defaultShortcut
    }
}
