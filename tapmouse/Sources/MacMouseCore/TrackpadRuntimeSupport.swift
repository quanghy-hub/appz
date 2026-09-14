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

    public var canRunWithPublicListener: Bool {
        self == .supported
    }

    public var canRunWithPrivateRecognizer: Bool {
        self == .supported || self == .privateRawTouch
    }
}

public enum TrackpadCaptureMode: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case publicListener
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
