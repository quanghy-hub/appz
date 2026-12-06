import Foundation
import Testing

/// B3 regression: AudioSessionCatalog.setVolume for a browserTab must call
/// BrowserAudioController.setVolume directly (one script) rather than doing a full scan.
///
/// We test this via MockBrowserAudioController injected through the BrowserAudioControlling
/// protocol added in this fix.
@Suite("AudioSessionCatalog Browser Tab Volume Tests")
struct AudioSessionCatalogBrowserTabTests {
    // MARK: - Helpers

    private func tabLine(window: Int, tab: Int, pid: String = "", title: String = "Tab",
                         media: Int = 1, audible: Int = 1,
                         url: String = "https://example.com") -> String
    {
        "\(window)\t\(tab)\t\(pid)\t\(title)\t\(media)\t\(audible)\t\(url)"
    }

    private func makeStore(suite: String) -> AudioVolumePreferenceStore {
        AudioVolumePreferenceStore(defaults: UserDefaults(suiteName: suite)!)
    }

    // MARK: - Direct addressing

    @Test("setVolume runs exactly one setVolume call, not a full scan", .timeLimit(.minutes(1)))
    @MainActor
    func setVolumeRunsOneScript() async {
        let suite = "test-B3-\(UUID())"
        let store = makeStore(suite: suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }

        let scanLine = tabLine(window: 1, tab: 2, pid: "1234", title: "Music")
        let engine = ProcessVolumeEngine()
        let controller = MockBrowserAudioController(tabLines: [scanLine])
        let catalog = AudioSessionCatalog(
            browserController: controller,
            volumeStore: store,
            processVolumeEngine: engine
        )

        // loadItems populates the browserTabIndex
        _ = await catalog.loadItems()

        let scanCallsAfterLoad = controller.audibleTabsCallCount
        #expect(scanCallsAfterLoad == 1)

        // Build the matching item
        let tabID = "Safari:window:1:tab:2"
        let item = AudioMixerItem(
            id: tabID,
            kind: .browserTab,
            processID: 1234,
            bundleIdentifier: "com.apple.Safari",
            title: "Music",
            subtitle: "Safari window 1, tab 2",
            isAudible: true,
            canSetVolume: true,
            volume: 1.0,
            maxVolume: 1.0,
            audioObjectIDs: []
        )

        await catalog.setVolume(0.5, for: item)

        // No additional scan should have occurred
        #expect(controller.audibleTabsCallCount == scanCallsAfterLoad)

        // Exactly one setVolume call with the right window/tab
        #expect(controller.setVolumeCalls.count == 1)
        let call = controller.setVolumeCalls[0]
        #expect(call.windowIndex == 1)
        #expect(call.tabIndex == 2)
        #expect(abs(call.volume - 0.5) < 0.001)
    }

    @Test("setVolume with unknown tab ID skips scan and does not crash", .timeLimit(.minutes(1)))
    @MainActor
    func setVolumeUnknownTabNoCrash() async {
        let suite = "test-B3b-\(UUID())"
        let store = makeStore(suite: suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }

        let engine = ProcessVolumeEngine()
        let controller = MockBrowserAudioController(tabLines: [])
        let catalog = AudioSessionCatalog(
            browserController: controller,
            volumeStore: store,
            processVolumeEngine: engine
        )

        _ = await catalog.loadItems()

        let unknownItem = AudioMixerItem(
            id: "Safari:window:99:tab:99",
            kind: .browserTab,
            processID: nil,
            bundleIdentifier: "com.apple.Safari",
            title: "Gone",
            subtitle: "",
            isAudible: false,
            canSetVolume: false,
            volume: 1.0,
            maxVolume: 1.0,
            audioObjectIDs: []
        )

        await catalog.setVolume(0.3, for: unknownItem)
        // No setVolume call should have been issued (item not in index)
        #expect(controller.setVolumeCalls.isEmpty)
        // No extra scan triggered
        #expect(controller.audibleTabsCallCount == 1)
    }

    // MARK: - Persistence only after a successful set (fix 7)

    private func browserItem(id: String, volume: Double = 1.0) -> AudioMixerItem {
        AudioMixerItem(
            id: id,
            kind: .browserTab,
            processID: 1234,
            bundleIdentifier: "com.apple.Safari",
            title: "Music",
            subtitle: "Safari window 1, tab 2",
            isAudible: true,
            canSetVolume: true,
            volume: volume,
            maxVolume: 1.0,
            audioObjectIDs: []
        )
    }

    @Test("browser tab volume is persisted after a successful set", .timeLimit(.minutes(1)))
    @MainActor
    func persistsAfterSuccessfulSet() async {
        let suite = "test-B3c-\(UUID())"
        let store = makeStore(suite: suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }

        let controller = MockBrowserAudioController(tabLines: [tabLine(window: 1, tab: 2, pid: "1234")])
        let catalog = AudioSessionCatalog(
            browserController: controller,
            volumeStore: store,
            processVolumeEngine: ProcessVolumeEngine()
        )
        _ = await catalog.loadItems()

        let item = browserItem(id: "Safari:window:1:tab:2")
        await catalog.setVolume(0.4, for: item)

        #expect(store.volume(for: item.id, maxVolume: 1.0) == 0.4)
    }

    @Test("browser tab volume is not persisted when the browser refuses the write", .timeLimit(.minutes(1)))
    @MainActor
    func doesNotPersistOnFailedSet() async {
        let suite = "test-B3d-\(UUID())"
        let store = makeStore(suite: suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }

        let controller = MockBrowserAudioController(tabLines: [tabLine(window: 1, tab: 2, pid: "1234")])
        controller.stubbedSetVolumeResult = false
        let catalog = AudioSessionCatalog(
            browserController: controller,
            volumeStore: store,
            processVolumeEngine: ProcessVolumeEngine()
        )
        _ = await catalog.loadItems()

        let item = browserItem(id: "Safari:window:1:tab:2")
        await catalog.setVolume(0.4, for: item)

        // The initial write and the single retry both failed: nothing must be remembered.
        #expect(controller.setVolumeCalls.count == 2)
        #expect(store.volume(for: item.id, maxVolume: 1.0) == 1.0, "A rejected write must not be persisted")
    }

    @Test("persisted browser tab volume is clamped to the UI range (1.0)", .timeLimit(.minutes(1)))
    @MainActor
    func persistingClampsToVisibleRange() async {
        let suite = "test-B3e-\(UUID())"
        let store = makeStore(suite: suite)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }

        let controller = MockBrowserAudioController(tabLines: [tabLine(window: 1, tab: 2, pid: "1234")])
        let catalog = AudioSessionCatalog(
            browserController: controller,
            volumeStore: store,
            processVolumeEngine: ProcessVolumeEngine()
        )
        _ = await catalog.loadItems()

        let item = browserItem(id: "Safari:window:1:tab:2")
        await catalog.setVolume(1.8, for: item)

        #expect(store.volume(for: item.id, maxVolume: 1.0) == 1.0)
        #expect(store.volume(for: item.id, maxVolume: ProcessVolumeEngine.maxVolume) == 1.0)
    }
}

// MARK: - Test doubles

final class MockBrowserAudioController: BrowserAudioControlling, @unchecked Sendable {
    struct SetVolumeCall: Sendable {
        let windowIndex: Int
        let tabIndex: Int
        let volume: Double
    }

    private let _lock = NSLock()
    private let tabLines: [String]
    private var _setVolumeCalls: [SetVolumeCall] = []
    private var _audibleTabsCallCount = 0

    var setVolumeCalls: [SetVolumeCall] {
        _lock.withLock { _setVolumeCalls }
    }

    var audibleTabsCallCount: Int {
        _lock.withLock { _audibleTabsCallCount }
    }

    init(tabLines: [String]) {
        self.tabLines = tabLines
    }

    func audibleTabs(matching _: Set<pid_t>) async -> [BrowserAudioTab] {
        _lock.withLock { _audibleTabsCallCount += 1 }
        return tabLines.compactMap { BrowserAudioTab(line: $0, browserName: "Safari") }
    }

    func setVolume(_ volume: Double, for tab: BrowserAudioTab) async -> Bool {
        _lock.withLock {
            _setVolumeCalls.append(SetVolumeCall(windowIndex: tab.windowIndex, tabIndex: tab.tabIndex, volume: volume))
        }
        return stubbedSetVolumeResult
    }

    /// Result returned by `setVolume`; set to `false` to model a browser that refuses the write.
    var stubbedSetVolumeResult = true
}
