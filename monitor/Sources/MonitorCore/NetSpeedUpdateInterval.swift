import Foundation

public enum NetSpeedUpdateInterval: Int, CaseIterable, Identifiable, Sendable {
    case oneSecond = 1
    case twoSeconds = 2
    case fiveSeconds = 5
    case tenSeconds = 10
    case thirtySeconds = 30

    /// Backward compatibility aliases
    public static var Sec1: NetSpeedUpdateInterval {
        .oneSecond
    }

    public static var Sec2: NetSpeedUpdateInterval {
        .twoSeconds
    }

    public static var Sec5: NetSpeedUpdateInterval {
        .fiveSeconds
    }

    public static var Sec10: NetSpeedUpdateInterval {
        .tenSeconds
    }

    public static var Sec30: NetSpeedUpdateInterval {
        .thirtySeconds
    }

    public var id: Int {
        rawValue
    }

    public var displayName: String {
        switch self {
        case .oneSecond: "1s"
        case .twoSeconds: "2s"
        case .fiveSeconds: "5s"
        case .tenSeconds: "10s"
        case .thirtySeconds: "30s"
        }
    }
}
