import Foundation

public enum NetSpeedUpdateInterval: Int, CaseIterable, Identifiable, Sendable {
    case oneSecond = 1
    case twoSeconds = 2
    case fiveSeconds = 5
    case tenSeconds = 10
    case thirtySeconds = 30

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
