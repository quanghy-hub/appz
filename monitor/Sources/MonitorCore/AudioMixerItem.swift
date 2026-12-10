import Foundation

public enum AudioMixerTargetKind: String, Hashable, Sendable {
    case app
    case browserTab
}

public struct AudioMixerItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let kind: AudioMixerTargetKind
    public let processID: pid_t?
    public let bundleIdentifier: String?
    public let title: String
    public let subtitle: String
    public let isAudible: Bool
    public let canSetVolume: Bool
    public var volume: Double
    public let maxVolume: Double
    public let audioObjectIDs: [UInt32]

    public init(
        id: String,
        kind: AudioMixerTargetKind,
        processID: pid_t?,
        bundleIdentifier: String?,
        title: String,
        subtitle: String,
        isAudible: Bool,
        canSetVolume: Bool,
        volume: Double,
        maxVolume: Double,
        audioObjectIDs: [UInt32]
    ) {
        self.id = id
        self.kind = kind
        self.processID = processID
        self.bundleIdentifier = bundleIdentifier
        self.title = title
        self.subtitle = subtitle
        self.isAudible = isAudible
        self.canSetVolume = canSetVolume
        self.volume = volume
        self.maxVolume = maxVolume
        self.audioObjectIDs = audioObjectIDs
    }

    /// Whether volume is at default (100% passthrough); threshold avoids floating-point noise
    public var isDefaultVolume: Bool {
        abs(volume - 1) < 0.005
    }

    /// Map from bundle identifier to browser display name used in displayTitle.
    private static let browserDisplayNames: [String: String] = [
        "com.apple.Safari": "Safari",
        "com.google.Chrome": "Chrome",
        "com.google.Chrome.canary": "Chrome Canary",
        "com.microsoft.edgemac": "Edge",
        "com.brave.Browser": "Brave",
        "company.thebrowser.Browser": "Arc",
        "com.vivaldi.Vivaldi": "Vivaldi",
        "com.operasoftware.Opera": "Opera",
        "net.imput.helium": "Helium",
        "org.chromium.Chromium": "Chromium"
    ]

    /// Display title optimized for menu presentation
    public var displayTitle: String {
        if kind == .browserTab, let bundleIdentifier {
            return Self.browserDisplayNames[bundleIdentifier] ?? "Trình duyệt"
        }
        return title
    }

    /// Returns a copy of this item with only the volume replaced.
    public func withVolume(_ newVolume: Double) -> AudioMixerItem {
        AudioMixerItem(
            id: id, kind: kind, processID: processID,
            bundleIdentifier: bundleIdentifier, title: title,
            subtitle: subtitle, isAudible: isAudible,
            canSetVolume: canSetVolume, volume: newVolume,
            maxVolume: maxVolume, audioObjectIDs: audioObjectIDs
        )
    }
}

public struct BrowserAudioTab: Identifiable, Hashable, Sendable {
    public let id: String
    public let browserName: String
    public let windowIndex: Int
    public let tabIndex: Int
    public let processID: pid_t?
    public let title: String
    public let url: String
    public let mediaElementCount: Int
    public let audibleMediaElementCount: Int

    public var canSetVolume: Bool {
        mediaElementCount > 0
    }

    public var isAudible: Bool {
        audibleMediaElementCount > 0
    }

    public var browserBundleIdentifier: String? {
        switch browserName {
        case "Safari":
            "com.apple.Safari"
        case "Google Chrome":
            "com.google.Chrome"
        default:
            nil
        }
    }

    public init?(line: String, browserName: String) {
        let fields = line.components(separatedBy: "\t")
        guard fields.count >= 7,
              let windowIndex = Int(fields[0]),
              let tabIndex = Int(fields[1]),
              let mediaCount = Int(fields[4]),
              let audibleCount = Int(fields[5]) else { return nil }

        self.browserName = browserName
        self.windowIndex = windowIndex
        self.tabIndex = tabIndex
        processID = Int32(fields[2])
        title = fields[3].isEmpty ? "Thẻ không tên" : fields[3]
        mediaElementCount = mediaCount
        audibleMediaElementCount = audibleCount
        url = fields[6]
        id = "\(browserName):window:\(windowIndex):tab:\(tabIndex)"
    }
}
