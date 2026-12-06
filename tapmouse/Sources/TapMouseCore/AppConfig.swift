import Foundation

public struct AppConfig: Codable, Hashable, Sendable {
    /// Phiên bản schema của `config.json`. Thiếu version (config cũ) → `legacyVersion`, rồi migrate
    /// lên `currentVersion`; nhờ vậy sau này có thể migrate theo version thay vì đoán hình dạng dữ liệu.
    public var version: Int
    public var general: GeneralSettings
    public var holdCombo: HoldComboSettings
    public var buttonActions: ButtonActionSettings
    public var trackpad: TrackpadSettings
    public var mouseScroll: MouseScrollSettings

    public static let currentVersion = 1

    /// Version của config không có trường `version` (schema trước khi có version).
    public static let legacyVersion = 0

    public init(
        version: Int = AppConfig.currentVersion,
        general: GeneralSettings = .default,
        holdCombo: HoldComboSettings = .default,
        buttonActions: ButtonActionSettings = .default,
        trackpad: TrackpadSettings = .default,
        mouseScroll: MouseScrollSettings = .default
    ) {
        self.version = version
        self.general = general
        self.holdCombo = holdCombo
        self.buttonActions = buttonActions
        self.trackpad = trackpad
        self.mouseScroll = mouseScroll
    }

    public static var `default`: AppConfig {
        AppConfig()
    }

    /// Version đã được nâng lên `currentVersion` nếu file ghi version cũ hơn (hoặc không ghi gì).
    /// Không hạ version của config mới hơn (app cũ đọc config mới) để không mất thông tin khi ghi lại.
    public static func migratedVersion(from rawVersion: Int) -> Int {
        rawVersion < currentVersion ? currentVersion : rawVersion
    }
}
