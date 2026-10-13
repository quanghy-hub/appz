import Foundation

public enum TapMouseConstants {
    public static let eventSourceTag: Int64 = 0x544150 // "TAP" ASCII
    public static let bounceGracePeriod: TimeInterval = 0.03
    public static let maximumBounceDistance: Double = 4.0
    public static let nativeClickTimestampOffset: UInt64 = 10_000_000
    /// Khoảng tách UP khỏi DOWN khi replay click. Post down+up cùng một batch
    /// làm NSMenu tracking thoát ngay → menu "zombie" không đóng được.
    public static let nativeClickUpSplitDelay: TimeInterval = 0.04
    /// Ngưỡng coi là drag thật khi giữ B1: chỉ di chuyển ≥ khoảng này mới post
    /// native down. Rung tay nhỏ khi giữ + nghiêng wheel bị nuốt để menu không
    /// mở nhầm → tách bạch combo với menu trong cùng một cú bấm.
    public static let dragActivationDistance: Double = 10.0
    public static let rawTouchFrameworkPath = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    public static let pressureEventTypeRawValue: UInt32 = 29
    public static let logMaxFileSize: UInt64 = 5 * 1024 * 1024
    public static let logMaxBackupCount = 3
    public static let configBackupMaxCount = 40
    public static let primaryHoldWatchdogTimeout: TimeInterval = 4.0
}
