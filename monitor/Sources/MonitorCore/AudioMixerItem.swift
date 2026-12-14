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
        self.canSetVolume = canSetVolume
        self.volume = volume
        self.maxVolume = maxVolume
        self.audioObjectIDs = audioObjectIDs
    }

    /// Whether volume is at default (100% passthrough); threshold avoids floating-point noise
    public var isDefaultVolume: Bool {
        VolumeMath.isPassthrough(volume)
    }

    /// Map from bundle identifier to browser display name used in displayTitle.
    private static let browserDisplayNames: [String: String] = {
        var names: [String: String] = [
            "com.google.Chrome.canary": "Chrome Canary",
            "com.microsoft.edgemac": "Edge",
            "com.brave.Browser": "Brave",
            "company.thebrowser.Browser": "Arc",
            "com.vivaldi.Vivaldi": "Vivaldi",
            "com.operasoftware.Opera": "Opera",
            "net.imput.helium": "Helium",
            "org.chromium.Chromium": "Chromium"
        ]
        for target in BrowserTarget.allCases {
            names[target.bundleIdentifier] = target.displayName
        }
        return names
    }()

    /// Display title optimized for menu presentation
    public var displayTitle: String {
        if kind == .browserTab, let bundleIdentifier {
            return Self.browserDisplayNames[bundleIdentifier] ?? "Trình duyệt"
        }
        return title
    }
}

public struct BrowserAudioTab: Identifiable, Hashable, Sendable {
    public let id: String
    public let browserName: String
    public let windowIndex: Int
    public let tabIndex: Int
    public let processID: pid_t?
    public let title: String
    /// Page URL from the scan (7th column); empty when the scan could not provide one.
    /// Kept so a volume write can verify it is still addressing the tab it scanned.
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
        BrowserTarget(browserName: browserName)?.bundleIdentifier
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
        url = fields.count > 6 ? fields[6] : ""
        mediaElementCount = mediaCount
        audibleMediaElementCount = audibleCount
        id = "\(browserName):window:\(windowIndex):tab:\(tabIndex)"
    }
}

/// Browsers whose tabs Monitor-Z can control. Single source of truth for bundle IDs,
/// AppleScript application names, and display names (previously duplicated in the
/// permission checker, browser controller/scripts, and this model).
public enum BrowserTarget: CaseIterable, Sendable {
    case safari
    case chrome

    public var bundleIdentifier: String {
        switch self {
        case .safari: "com.apple.Safari"
        case .chrome: "com.google.Chrome"
        }
    }

    /// Name carried by `BrowserAudioTab.browserName` and matched in volume scripts.
    public var browserName: String {
        switch self {
        case .safari: "Safari"
        case .chrome: "Google Chrome"
        }
    }

    /// AppleScript `tell application "..."` name.
    public var applicationName: String {
        browserName
    }

    /// Short display name for mixer rows.
    public var displayName: String {
        switch self {
        case .safari: "Safari"
        case .chrome: "Chrome"
        }
    }

    public init?(browserName: String) {
        switch browserName {
        case BrowserTarget.safari.browserName: self = .safari
        case BrowserTarget.chrome.browserName: self = .chrome
        default: return nil
        }
    }

    public init?(bundleIdentifier: String) {
        switch bundleIdentifier {
        case BrowserTarget.safari.bundleIdentifier: self = .safari
        case BrowserTarget.chrome.bundleIdentifier: self = .chrome
        default: return nil
        }
    }
}

/// Shared volume clamp/passthrough math (engine, preference store, and mixer model).
public enum VolumeMath {
    /// Non-finite values fall back to neutral 1.0; otherwise clamped to `0...maxVolume`.
    public static func clamp(_ volume: Double, maxVolume: Double) -> Double {
        guard volume.isFinite else { return 1 }
        return min(max(volume, 0), maxVolume)
    }

    /// Volume within 0.5% of 1.0 is passthrough (no processing needed).
    public static func isPassthrough(_ volume: Double) -> Bool {
        abs(volume - 1) < 0.005
    }
}
