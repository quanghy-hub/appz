import Foundation
import MacMouseCore

enum SettingsConfigArchive {
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    static func encode(_ config: AppConfig) throws -> Data {
        try encoder.encode(config)
    }

    static func decode(_ data: Data) throws -> AppConfig {
        var config = try JSONDecoder().decode(AppConfig.self, from: data)
        config.holdCombo.layers = config.holdCombo.layers.normalizedForAllPrimaryButtons()
        config.buttonActions.profiles = config.buttonActions.profiles.normalizedForAllButtons()
        config.trackpad.mappings = config.trackpad.mappings.normalizedForAllTrackpadGestures()
        return config
    }

    static func shellCommands(in config: AppConfig) -> [String] {
        let actions = config.holdCombo.layers.flatMap(\.secondaryMappings).compactMap(\.effectiveAction)
            + config.buttonActions.profiles.flatMap(\.mappings).compactMap(\.effectiveAction)
            + config.trackpad.mappings.compactMap(\.effectiveAction)

        return actions.compactMap { action in
            guard case let .shellCommand(command) = action else {
                return nil
            }
            return command
        }
    }
}
