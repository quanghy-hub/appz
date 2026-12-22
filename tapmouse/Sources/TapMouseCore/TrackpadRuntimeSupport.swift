import Foundation

public enum TrackpadRuntimeSupport: String, Codable, Hashable, Sendable {
    case supported
    case privateRawTouch
    case systemOwned
    case planned

    public var displayName: String {
        TapMouseStrings.TrackpadRuntimeSupports.displayName(self)
    }

    public var detail: String {
        TapMouseStrings.TrackpadRuntimeSupports.detail(self)
    }

    public var canRunWithPrivateRecognizer: Bool {
        self == .supported || self == .privateRawTouch
    }
}

public enum TrackpadCaptureMode: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    /// NOTE (#39): `publicListener` case deleted — only private raw touch is supported.
    /// Legacy JSON `"publicListener"` fails enum decode and is lossily mapped to
    /// `.privateRawTouch` by `TrackpadSettings` decoding.
    case privateRawTouch

    public static var allCases: [TrackpadCaptureMode] {
        [.privateRawTouch]
    }

    public var id: String {
        rawValue
    }

    public var displayName: String {
        TapMouseStrings.TrackpadCaptureModes.displayName(self)
    }
}
