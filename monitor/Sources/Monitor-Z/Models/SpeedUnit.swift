import Foundation

enum SpeedUnit: String, CaseIterable, Identifiable {
    case auto = "Auto"
    case kb = "KB/s"
    case mb = "MB/s"
    case bytes = "B/s"
    case bits = "bps"

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .auto: "Tự động"
        default: rawValue
        }
    }

    /// Short unit suffix appended to fixed-unit menu bar numbers.
    /// Auto mode already embeds its own letter (B/K/M/G/T), so it stays empty there.
    var menuBarSuffix: String {
        switch self {
        case .auto: ""
        case .kb: "K"
        case .mb: "M"
        case .bytes: "B"
        case .bits: "b"
        }
    }
}
