import AppzHotKey
import Combine
import Foundation

@MainActor
public final class ScreenRecordingSettings: ObservableObject {
    public static let shared = ScreenRecordingSettings()

    public static let defaultWindowShortcutText = "control+option+w"

    private enum Keys {
        static let outputDirectoryPath = "screenRecordingOutputDirectoryPath"
        static let windowShortcutText = "screenRecordingWindowShortcutText"
    }

    private let defaults: UserDefaults
    private let fileManager: FileManager

    @Published public var outputDirectoryPath: String {
        didSet {
            defaults.set(outputDirectoryPath, forKey: Keys.outputDirectoryPath)
        }
    }

    @Published public var windowShortcutText: String {
        didSet {
            defaults.set(windowShortcutText, forKey: Keys.windowShortcutText)
        }
    }

    public init(defaults: UserDefaults = RuntimeEnvironment.defaultUserDefaults, fileManager: FileManager = .default) {
        self.defaults = defaults
        self.fileManager = fileManager
        outputDirectoryPath = defaults.string(forKey: Keys.outputDirectoryPath)
            ?? Self.defaultOutputDirectoryPath(fileManager: fileManager)
        windowShortcutText = defaults.string(forKey: Keys.windowShortcutText)
            ?? Self.defaultWindowShortcutText
    }

    public var windowShortcut: AppzShortcut? {
        AppzShortcut.parseGlobalHotKey(windowShortcutText)
    }

    public func resolvedOutputDirectoryURL() -> URL {
        Self.resolvedOutputDirectoryURL(path: outputDirectoryPath, fileManager: fileManager)
    }

    public static func defaultOutputDirectoryPath(fileManager: FileManager = .default) -> String {
        fileManager.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path
            ?? NSHomeDirectory().appending("/Downloads")
    }

    public static func resolvedOutputDirectoryURL(path: String, fileManager: FileManager = .default) -> URL {
        let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawPath = trimmedPath.isEmpty ? defaultOutputDirectoryPath(fileManager: fileManager) : trimmedPath
        let expandedPath = NSString(string: rawPath).expandingTildeInPath
        return URL(fileURLWithPath: expandedPath, isDirectory: true)
    }
}
