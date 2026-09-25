import Foundation

enum NetSpeedUpdateInterval: Int, CaseIterable, Identifiable {
    case oneSecond = 1
    case twoSeconds = 2
    case fiveSeconds = 5
    case tenSeconds = 10
    case thirtySeconds = 30

    /// Backward compatibility aliases
    static var Sec1: NetSpeedUpdateInterval {
        .oneSecond
    }

    static var Sec2: NetSpeedUpdateInterval {
        .twoSeconds
    }

    static var Sec5: NetSpeedUpdateInterval {
        .fiveSeconds
    }

    static var Sec10: NetSpeedUpdateInterval {
        .tenSeconds
    }

    static var Sec30: NetSpeedUpdateInterval {
        .thirtySeconds
    }

    var id: Int {
        rawValue
    }

    var displayName: String {
        switch self {
        case .oneSecond: "1s"
        case .twoSeconds: "2s"
        case .fiveSeconds: "5s"
        case .tenSeconds: "10s"
        case .thirtySeconds: "30s"
        }
    }
}
