import AppKit
import CoreAudio
import Foundation

actor AudioSessionCatalog {
    private let browserController: BrowserAudioControlling
    private let volumeStore: AudioVolumePreferenceStore
    private let processVolumeEngine: ProcessVolumeEngine
    /// Maps AudioMixerItem.id -> BrowserAudioTab for direct-addressing volume sets.
    private var browserTabIndex: [String: BrowserAudioTab] = [:]

    init(
        browserController: BrowserAudioControlling = BrowserAudioController(),
        volumeStore: AudioVolumePreferenceStore = AudioVolumePreferenceStore(),
        processVolumeEngine: ProcessVolumeEngine
    ) {
        self.browserController = browserController
        self.volumeStore = volumeStore
        self.processVolumeEngine = processVolumeEngine
    }

    func loadItems() async -> [AudioMixerItem] {
        let sessions = await audioOutputSessions()
        let audiblePIDs = Set(sessions.compactMap(\.processID))
        let browserTabs = await browserController.audibleTabs(matching: audiblePIDs)
        let tabProcessIDs = Set(browserTabs.compactMap(\.processID))

        let appItems = sessions
            .filter(\.isRunningOutput)
            .filter { session in
                guard let processID = session.processID else { return true }
                return !tabProcessIDs.contains(processID)
            }
            .map { self.item(for: $0) }

        browserTabIndex = Dictionary(uniqueKeysWithValues: browserTabs.map { ($0.id, $0) })
        let tabItems = browserTabs.map { self.item(for: $0) }
        let items = (tabItems + appItems).sorted { lhs, rhs in
            if lhs.canSetVolume != rhs.canSetVolume {
                return lhs.canSetVolume
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
        await processVolumeEngine.reconcile(activeTargets: Dictionary(uniqueKeysWithValues: appItems.map { (
            $0.id,
            $0.audioObjectIDs
        ) }))
        return items
    }

    func setVolume(_ volume: Double, for item: AudioMixerItem) async {
        switch item.kind {
        case .app:
            // Persist only once the engine accepted the value, so a stored preference never claims a
            // volume that was not applied.
            await processVolumeEngine.apply(volume: volume, targetID: item.id, audioObjectIDs: item.audioObjectIDs)
            volumeStore.setVolume(volume, for: item.id, maxVolume: item.maxVolume)
        case .browserTab:
            // Use the window/tab index already carried by the item for direct tab addressing
            // (avoids re-scanning all tabs on every slider move).
            guard let tab = browserTabIndex[item.id] else {
                logger.warning("AudioSessionCatalog: browserTab not in index for item \(item.id)")
                return
            }
            var didSet = await browserController.setVolume(volume, for: tab)
            if !didSet {
                // One refresh attempt: scan to check whether the tab still exists.
                logger.warning("AudioSessionCatalog: failed to set volume for tab \(item.id), refreshing")
                let tabs = await browserController.audibleTabs(matching: [])
                if let refreshedTab = tabs.first(where: { $0.id == item.id }) {
                    didSet = await browserController.setVolume(volume, for: refreshedTab)
                    if !didSet {
                        logger.warning("AudioSessionCatalog: volume set failed after refresh for \(item.id)")
                    }
                } else {
                    logger.warning("AudioSessionCatalog: browser tab \(item.id) not found after refresh")
                }
            }
            // Only remember the preference when the browser actually applied it.
            if didSet {
                volumeStore.setVolume(volume, for: item.id, maxVolume: item.maxVolume)
            }
        }
    }

    func stop() async {
        await processVolumeEngine.stopAll()
    }

    private func audioOutputSessions() async -> [AudioOutputSession] {
        guard #available(macOS 14.4, *) else { return [] }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        var groups: [pid_t: AudioOutputSessionBuilder] = [:]

        for objectID in audioProcessObjectIDs() {
            var pid: pid_t = -1
            guard read(objectID, kAudioProcessPropertyPID, &pid), pid > 0, pid != ownPID else {
                continue
            }

            let ownerPID = ResponsibleAudioProcessResolver.ownerPID(for: pid)

            // NSRunningApplication must be accessed on MainActor
            let appInfo: RunningAppInfo? = await MainActor.run {
                guard let app = NSRunningApplication(processIdentifier: ownerPID) else { return nil }
                return RunningAppInfo(
                    bundleID: app.bundleIdentifier,
                    name: app.localizedName ?? "PID \(ownerPID)",
                    isRegular: app.activationPolicy == .regular
                )
            }
            guard let appInfo, appInfo.isRegular else {
                continue
            }

            var runningOutput: UInt32 = 0
            _ = read(objectID, kAudioProcessPropertyIsRunningOutput, &runningOutput)

            let displayName = appInfo.name.isEmpty
                // NSRunningApplication is AppKit state: read the fallback name on the main actor.
                ? await MainActor.run {
                    ResponsibleAudioProcessResolver.displayName(for: ownerPID, fallback: "PID \(ownerPID)")
                }
                : appInfo.name
            var builder = groups[ownerPID] ?? AudioOutputSessionBuilder(
                processID: ownerPID,
                bundleID: appInfo.bundleID,
                name: displayName
            )
            builder.audioObjectIDs.append(objectID)
            builder.isRunningOutput = builder.isRunningOutput || runningOutput != 0
            groups[ownerPID] = builder
        }

        return groups.values.map(\.session).filter(\.isRunningOutput).sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private nonisolated func audioProcessObjectIDs() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var expectedSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &expectedSize
        ) ==
            noErr
        else {
            logger.warning("Failed to get audio process list size")
            return []
        }

        guard expectedSize > 0 else {
            logger.warning("Audio process list size is 0")
            return []
        }

        var actualSize = expectedSize
        var objectIDs = [AudioObjectID](repeating: 0, count: Int(expectedSize) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &actualSize,
            &objectIDs
        ) == noErr else {
            logger.warning("Failed to get audio process list data")
            return []
        }
        return Array(objectIDs.prefix(Int(actualSize) / MemoryLayout<AudioObjectID>.size))
    }

    private nonisolated func read<T>(
        _ objectID: AudioObjectID,
        _ selector: AudioObjectPropertySelector,
        _ value: inout T
    ) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, pointer) == noErr
        }
    }

    private func item(for session: AudioOutputSession) -> AudioMixerItem {
        let volume = volumeStore.volume(for: session.id, maxVolume: ProcessVolumeEngine.maxVolume)

        return AudioMixerItem(
            id: session.id,
            kind: .app,
            processID: session.processID,
            bundleIdentifier: session.bundleID,
            title: session.name,
            subtitle: "Đầu ra âm thanh ứng dụng",
            isAudible: session.isRunningOutput,
            canSetVolume: true,
            volume: volume,
            maxVolume: ProcessVolumeEngine.maxVolume,
            audioObjectIDs: session.audioObjectIDs
        )
    }

    private func item(for tab: BrowserAudioTab) -> AudioMixerItem {
        let subtitle = "\(tab.browserName) cửa sổ \(tab.windowIndex), thẻ \(tab.tabIndex)"
        return AudioMixerItem(
            id: tab.id,
            kind: .browserTab,
            processID: tab.processID,
            bundleIdentifier: tab.browserBundleIdentifier,
            title: tab.title,
            subtitle: subtitle,
            isAudible: tab.isAudible,
            canSetVolume: tab.canSetVolume,
            volume: volumeStore.volume(for: tab.id, maxVolume: 1),
            maxVolume: 1,
            audioObjectIDs: []
        )
    }
}

private struct AudioOutputSessionBuilder {
    let processID: pid_t
    let bundleID: String?
    let name: String
    var audioObjectIDs: [AudioObjectID] = []
    var isRunningOutput = false

    var session: AudioOutputSession {
        AudioOutputSession(
            processID: processID,
            bundleID: bundleID,
            name: name,
            audioObjectIDs: audioObjectIDs.sorted(),
            isRunningOutput: isRunningOutput
        )
    }
}

private struct AudioOutputSession {
    let processID: pid_t?
    let bundleID: String?
    let name: String
    let audioObjectIDs: [UInt32]
    let isRunningOutput: Bool

    var id: String {
        if let bundleID, !bundleID.isEmpty {
            return "app:\(bundleID)"
        }
        if let processID {
            return "pid:\(processID)"
        }
        return "app:\(name)"
    }
}

/// Provides audio session discovery and volume control.
protocol AudioSessionProviding: Sendable {
    func loadItems() async -> [AudioMixerItem]
    func setVolume(_ volume: Double, for item: AudioMixerItem) async
    func stop() async
}

extension AudioSessionCatalog: AudioSessionProviding {}

/// Owner app details for an audio process, read on the MainActor.
private struct RunningAppInfo: Sendable {
    let bundleID: String?
    let name: String
    let isRegular: Bool
}
