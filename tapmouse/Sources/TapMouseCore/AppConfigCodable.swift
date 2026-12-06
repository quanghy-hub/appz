import Foundation

/// Khoá JSON của `AppConfig` (giữ nguyên tên field để tương thích config cũ).
private enum AppConfigCodingKeys: String, CodingKey {
    case version
    case general
    case holdCombo
    case buttonActions
    case trackpad
    case mouseScroll
}

/// Decode/encode tolerant: thiếu hoặc sai kiểu ở một nhóm setting chỉ rơi về default của nhóm đó
/// (xem `LossyDecoding`), không làm hỏng cả config.
public extension AppConfig {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: AppConfigCodingKeys.self)
        // Config cũ không có `version` → `legacyVersion` (0), sau đó migrate lên `currentVersion`.
        let rawVersion = container.decodeLossy(Int.self, forKey: .version, from: decoder, fallback: Self.legacyVersion)
        version = Self.migratedVersion(from: rawVersion)
        if version != rawVersion {
            ConfigDecodeContext.recordMigration(decoder, from: rawVersion)
        }
        general = container.decodeLossy(GeneralSettings.self, forKey: .general, from: decoder, fallback: .default)
        holdCombo = container.decodeLossy(HoldComboSettings.self, forKey: .holdCombo, from: decoder, fallback: .default)
        buttonActions = container.decodeLossy(ButtonActionSettings.self, forKey: .buttonActions, from: decoder, fallback: .default)
        trackpad = container.decodeLossy(TrackpadSettings.self, forKey: .trackpad, from: decoder, fallback: .default)
        mouseScroll = container.decodeLossy(MouseScrollSettings.self, forKey: .mouseScroll, from: decoder, fallback: .default)
        holdCombo.layers = holdCombo.layers.normalizedForAllPrimaryButtons()
        buttonActions.profiles = buttonActions.profiles.normalizedForAllButtons()
        trackpad.mappings = trackpad.mappings.normalizedForAllTrackpadGestures()
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: AppConfigCodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(general, forKey: .general)
        try container.encode(holdCombo, forKey: .holdCombo)
        try container.encode(buttonActions, forKey: .buttonActions)
        try container.encode(trackpad, forKey: .trackpad)
        try container.encode(mouseScroll, forKey: .mouseScroll)
    }
}
