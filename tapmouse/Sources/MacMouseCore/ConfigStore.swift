import Foundation

public struct AppConfig: Codable, Hashable, Sendable {
    public var general: GeneralSettings
    public var holdCombo: HoldComboSettings
    public var buttonActions: ButtonActionSettings
    public var trackpad: TrackpadSettings
    public var mouseScroll: MouseScrollSettings

    public init(
        general: GeneralSettings = .default,
        holdCombo: HoldComboSettings = .default,
        buttonActions: ButtonActionSettings = .default,
        trackpad: TrackpadSettings = .default,
        mouseScroll: MouseScrollSettings = .default
    ) {
        self.general = general
        self.holdCombo = holdCombo
        self.buttonActions = buttonActions
        self.trackpad = trackpad
        self.mouseScroll = mouseScroll
    }

    public static var `default`: AppConfig {
        AppConfig()
    }

    private enum CodingKeys: String, CodingKey {
        case general
        case holdCombo
        case buttonActions
        case trackpad
        case mouseScroll
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        general = try container.decodeIfPresent(GeneralSettings.self, forKey: .general) ?? .default
        holdCombo = try container.decodeIfPresent(HoldComboSettings.self, forKey: .holdCombo) ?? .default
        buttonActions = try container.decodeIfPresent(ButtonActionSettings.self, forKey: .buttonActions) ?? .default
        trackpad = try container.decodeIfPresent(TrackpadSettings.self, forKey: .trackpad) ?? .default
        mouseScroll = try container.decodeIfPresent(MouseScrollSettings.self, forKey: .mouseScroll) ?? .default
        holdCombo.layers = holdCombo.layers.normalizedForAllPrimaryButtons()
        buttonActions.profiles = buttonActions.profiles.normalizedForAllButtons()
        trackpad.mappings = trackpad.mappings.normalizedForAllTrackpadGestures()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(general, forKey: .general)
        try container.encode(holdCombo, forKey: .holdCombo)
        try container.encode(buttonActions, forKey: .buttonActions)
        try container.encode(trackpad, forKey: .trackpad)
        try container.encode(mouseScroll, forKey: .mouseScroll)
    }
}

public final class ConfigStore: @unchecked Sendable {
    public let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    private static let backupDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter
    }()

    private static let backupDateFormatterQueue = DispatchQueue(label: "tapmouse.configstore.dateformatter")

    public init(fileURL: URL = ConfigStore.defaultFileURL()) {
        self.fileURL = fileURL
        encoder = JSONEncoder()
        decoder = JSONDecoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    }

    public static func defaultFileURL() -> URL {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.homeDirectoryForCurrentUser

        return applicationSupport
            .appendingPathComponent("TapMouse", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    public func load() throws -> AppConfig {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return .default
        }

        let data = try Data(contentsOf: fileURL)
        do {
            var config = try decoder.decode(AppConfig.self, from: data)
            config.holdCombo.layers = config.holdCombo.layers.normalizedForAllPrimaryButtons()
            config.buttonActions.profiles = config.buttonActions.profiles.normalizedForAllButtons()
            config.trackpad.mappings = config.trackpad.mappings.normalizedForAllTrackpadGestures()
            return config
        } catch {
            let backupURL = try? writeBackup(data: data, prefix: "config-decode-failed")
            throw ConfigStoreError.decodeFailed(error, backupURL: backupURL)
        }
    }

    public func save(_ config: AppConfig) throws {
        let directoryURL = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let data = try encoder.encode(config)
        if let existingData = try? Data(contentsOf: fileURL), existingData != data {
            try writePreviousBackup(data: existingData)
            try writeBackup(data: existingData, prefix: "config")
            try pruneBackups()
        }
        try data.write(to: fileURL, options: [.atomic])
    }

    private func writePreviousBackup(data: Data) throws {
        let previousURL = fileURL.deletingLastPathComponent().appendingPathComponent("config.previous.json")
        try data.write(to: previousURL, options: [.atomic])
    }

    @discardableResult
    private func writeBackup(data: Data, prefix: String) throws -> URL {
        let directoryURL = fileURL.deletingLastPathComponent()
        let backupDirectoryURL = directoryURL.appendingPathComponent("Backups", isDirectory: true)
        try FileManager.default.createDirectory(at: backupDirectoryURL, withIntermediateDirectories: true)
        let backupURL = backupDirectoryURL.appendingPathComponent("\(prefix)-\(Self.backupTimestamp()).json")
        try data.write(to: backupURL, options: [.atomic])
        return backupURL
    }

    private func pruneBackups(maxCount: Int = TapMouseConstants.configBackupMaxCount) throws {
        let backupDirectoryURL = fileURL.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true)
        guard FileManager.default.fileExists(atPath: backupDirectoryURL.path) else {
            return
        }

        let backupURLs = try FileManager.default.contentsOfDirectory(
            at: backupDirectoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )
        let sortedBackupURLs = backupURLs.sorted { left, right in
            let leftDate = (try? left.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rightDate = (try? right.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return leftDate > rightDate
        }

        for backupURL in sortedBackupURLs.dropFirst(maxCount) {
            do {
                try FileManager.default.removeItem(at: backupURL)
            } catch {
                fputs("[TapMouse] Could not prune backup \(backupURL.lastPathComponent): \(error)\n", stderr)
            }
        }
    }

    private static func backupTimestamp() -> String {
        backupDateFormatterQueue.sync {
            backupDateFormatter.string(from: Date())
        }
    }
}

public enum ConfigStoreError: Error, LocalizedError {
    case decodeFailed(Error, backupURL: URL?)

    public var errorDescription: String? {
        switch self {
        case let .decodeFailed(error, backupURL):
            let backupMessage = backupURL.map { " Backup saved at \($0.path)." } ?? ""
            return "Could not decode TapMouse config: \(error.localizedDescription).\(backupMessage)"
        }
    }
}
