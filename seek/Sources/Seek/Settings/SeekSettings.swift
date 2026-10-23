import AppzFoundation
import AppzHotKey
import Foundation

@MainActor
final class SeekSettings: ObservableObject {
    static let defaultShortcut = AppzShortcut(modifiers: [.option], keyCode: 49, keyLabel: "Space")

    private static let shortcutKey = "seek.shortcut"
    private static let smartPasteKey = "seek.smartPaste"

    private let defaults: UserDefaults

    @Published var shortcut: AppzShortcut? {
        didSet { persistShortcut() }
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
        shortcut = Self.loadShortcut(from: defaults)
        smartPasteEnabled = defaults.object(forKey: Self.smartPasteKey) as? Bool ?? true
    }

    private static func loadShortcut(from defaults: UserDefaults) -> AppzShortcut? {
        guard let data = defaults.data(forKey: shortcutKey) else { return defaultShortcut }
        if data.isEmpty {
            return nil
        }
        return (try? JSONDecoder().decode(AppzShortcut.self, from: data)) ?? defaultShortcut
    }

    private func persistShortcut() {
        guard let shortcut else {
            defaults.set(Data(), forKey: Self.shortcutKey)
            return
        }
        if let data = try? JSONEncoder().encode(shortcut) {
            defaults.set(data, forKey: Self.shortcutKey)
        }
    }
}
