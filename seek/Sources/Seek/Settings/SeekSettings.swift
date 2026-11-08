import AppzFoundation
import AppzHotKey
import Combine
import Foundation
import os.log

@MainActor
final class SeekSettings: ObservableObject {
    static let defaultShortcut = AppzShortcut(modifiers: [.option], keyCode: 49, keyLabel: "Space")

    private static let shortcutKey = "seek.shortcut"
    private static let smartPasteKey = "seek.smartPaste"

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

    var launchAtLogin: Bool {
        get { LaunchAtLoginManager.shared.isEnabled }
        set {
            try? LaunchAtLoginManager.shared.setEnabled(newValue)
            objectWillChange.send()
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        _shortcut = Self.loadShortcut(from: defaults)
        smartPasteEnabled = defaults.object(forKey: Self.smartPasteKey) as? Bool ?? true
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
