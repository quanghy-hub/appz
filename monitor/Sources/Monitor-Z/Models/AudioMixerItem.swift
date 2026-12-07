import Foundation

enum AudioMixerTargetKind: String, Hashable {
    case app
    case browserTab
}

struct AudioMixerItem: Identifiable, Hashable {
    let id: String
    let kind: AudioMixerTargetKind
    let processID: pid_t?
    let bundleIdentifier: String?
    let title: String
    let subtitle: String
    let isAudible: Bool
    let canSetVolume: Bool
    var volume: Double
    let maxVolume: Double
    let audioObjectIDs: [UInt32]

    /// Whether volume is at default (100% passthrough); threshold avoids floating-point noise
    var isDefaultVolume: Bool {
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
    var displayTitle: String {
        if kind == .browserTab, let bundleIdentifier {
            return Self.browserDisplayNames[bundleIdentifier] ?? "Trình duyệt"
        }
        return title
    }

    /// Returns a copy of this item with only the volume replaced.
    func withVolume(_ newVolume: Double) -> AudioMixerItem {
        AudioMixerItem(
            id: id, kind: kind, processID: processID,
            bundleIdentifier: bundleIdentifier, title: title,
            subtitle: subtitle, isAudible: isAudible,
            canSetVolume: canSetVolume, volume: newVolume,
            maxVolume: maxVolume, audioObjectIDs: audioObjectIDs
        )
    }
}

struct BrowserAudioTab: Identifiable, Hashable {
    let id: String
    let browserName: String
    let windowIndex: Int
    let tabIndex: Int
    let processID: pid_t?
    let title: String
    let url: String
    let mediaElementCount: Int
    let audibleMediaElementCount: Int

    var canSetVolume: Bool {
        mediaElementCount > 0
    }

    var isAudible: Bool {
        audibleMediaElementCount > 0
    }

    var browserBundleIdentifier: String? {
        switch browserName {
        case "Safari":
            "com.apple.Safari"
        case "Google Chrome":
            "com.google.Chrome"
        default:
            nil
        }
    }

    init?(line: String, browserName: String) {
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
