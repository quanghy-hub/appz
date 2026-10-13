import Foundation

public struct GeneralSettings: Codable, Hashable, Sendable {
    public var launchAtLogin: Bool

    public init(launchAtLogin: Bool = false) {
        self.launchAtLogin = launchAtLogin
    }

    public static var `default`: GeneralSettings {
        GeneralSettings(launchAtLogin: false)
    }
}
