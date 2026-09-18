import Foundation

public enum TapMouseConstants {
    public static let eventSourceTag: Int64 = 0x544150 // "TAP" ASCII
    public static let bounceGracePeriod: TimeInterval = 0.03
    public static let maximumBounceDistance: Double = 4.0
    public static let nativeClickTimestampOffset: UInt64 = 10_000_000
    public static let rawTouchFrameworkPath = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    public static let pressureEventTypeRawValue: UInt32 = 29
    public static let logMaxFileSize: UInt64 = 5 * 1024 * 1024
    public static let logMaxBackupCount = 3
    public static let configBackupMaxCount = 40
    public static let primaryHoldWatchdogTimeout: TimeInterval = 4.0
}
