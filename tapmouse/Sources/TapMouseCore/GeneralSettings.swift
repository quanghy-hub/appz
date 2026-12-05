import Foundation

public struct GeneralSettings: Codable, Hashable, Sendable {
    public var launchAtLogin: Bool

    public init(launchAtLogin: Bool = false) {
        self.launchAtLogin = launchAtLogin
    }

    public static var `default`: GeneralSettings {
        GeneralSettings(launchAtLogin: false)
    }

    private enum CodingKeys: String, CodingKey {
        case launchAtLogin
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        launchAtLogin = container.decodeLossy(Bool.self, forKey: .launchAtLogin, from: decoder, fallback: false)
    }
}
