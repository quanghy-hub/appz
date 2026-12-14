import Foundation

public struct NetTrafficStat: Sendable {
    public var inBytesPerSec: Double = 0.0
    public var outBytesPerSec: Double = 0.0
    public var lastInBytes: UInt32 = 0
    public var lastOutBytes: UInt32 = 0
    public var lastTime: Date?
    public var hasPrevious = false
    public init() {}
}
