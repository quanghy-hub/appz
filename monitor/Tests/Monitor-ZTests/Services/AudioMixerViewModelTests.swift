import Testing

actor MockAudioCatalog: AudioSessionProviding {
    var items: [AudioMixerItem]
    var lastVolume: Double?
    var lastItemID: String?
    var stopCallCount = 0

    init(items: [AudioMixerItem] = []) {
        self.items = items
    }

    func loadItems() async -> [AudioMixerItem] {
        items
    }

    func setVolume(_ volume: Double, for item: AudioMixerItem) async {
        lastVolume = volume
        lastItemID = item.id
        setVolumeCallCount += 1
    }

    var setVolumeCallCount = 0

    func getSetVolumeCallCount() async -> Int {
        setVolumeCallCount
    }

    func getLastVolume() async -> Double? {
        lastVolume
    }

    func stop() async {
        stopCallCount += 1
    }

    func getStopCallCount() async -> Int {
        stopCallCount
    }
}

@Suite("AudioMixerViewModel Tests")
@MainActor
struct AudioMixerViewModelTests {
    @Test("Initial state")
    func initial() {
        let vm = AudioMixerViewModel(audioSessionCatalog: MockAudioCatalog())
        #expect(vm.audioMixerItems.isEmpty)
        #expect(vm.isAudioMixerRefreshing == false)
    }

    @Test("Refresh loads items")
    func refreshLoads() async {
        let catalog = MockAudioCatalog(items: [
            AudioMixerItem(
                id: "app:com.test",
                kind: .app,
                processID: 1,
                bundleIdentifier: "com.test",
                title: "Test",
                subtitle: "sub",
                isAudible: true,
                canSetVolume: true,
                volume: 1,
                maxVolume: 2,
                audioObjectIDs: [1]
            )
        ])
        let vm = AudioMixerViewModel(audioSessionCatalog: catalog)
        vm.refreshAudioMixer()
        let loaded = await TestHelpers.eventually { await MainActor.run { vm.audioMixerItems.count == 1 } }
        #expect(loaded)
        #expect(vm.audioMixerItems.count == 1)
        #expect(vm.audioMixerStatus == "")
    }

    @Test("Refresh with no items shows status")
    func refreshEmpty() async {
        let catalog = MockAudioCatalog(items: [])
        let vm = AudioMixerViewModel(audioSessionCatalog: catalog)
        vm.refreshAudioMixer()
        let done = await TestHelpers.eventually { await MainActor.run { !vm.isAudioMixerRefreshing } }
        #expect(done)
        #expect(vm.audioMixerStatus == "Không phát hiện ứng dụng đang phát.")
    }

    @Test("Set volume updates optimistically")
    func optimisticUpdate() async {
        let catalog = MockAudioCatalog(items: [
            AudioMixerItem(
                id: "a1",
                kind: .app,
                processID: 1,
                bundleIdentifier: "com.test",
                title: "T",
                subtitle: "s",
                isAudible: true,
                canSetVolume: true,
                volume: 1,
                maxVolume: 2,
                audioObjectIDs: [1]
            )
        ])
        let vm = AudioMixerViewModel(audioSessionCatalog: catalog, commitDebounceNanoseconds: 0)
        vm.refreshAudioMixer()
        let loaded = await TestHelpers.eventually { await MainActor.run { vm.audioMixerItems.count == 1 } }
        #expect(loaded)
        vm.setAudioVolume(0.5, for: "a1", commitImmediately: true)
        #expect(vm.audioMixerItems.first?.volume == 0.5)
        let committed = await TestHelpers.eventually { await catalog.getLastVolume() == 0.5 }
        #expect(committed)
        #expect(await catalog.getLastVolume() == 0.5)
    }

    @Test("A newer slider move cancels the pending debounced commit")
    func newerMoveCancelsPendingCommit() async {
        let catalog = MockAudioCatalog(items: [
            AudioMixerItem(
                id: "a1",
                kind: .app,
                processID: 1,
                bundleIdentifier: "com.test",
                title: "T",
                subtitle: "s",
                isAudible: true,
                canSetVolume: true,
                volume: 1,
                maxVolume: 2,
                audioObjectIDs: [1]
            )
        ])
        let vm = AudioMixerViewModel(audioSessionCatalog: catalog, commitDebounceNanoseconds: 120_000_000)
        vm.refreshAudioMixer()
        let loaded = await TestHelpers.eventually { await MainActor.run { vm.audioMixerItems.count == 1 } }
        #expect(loaded)

        vm.setAudioVolume(0.5, for: "a1")
        vm.setAudioVolume(0.2, for: "a1")

        let committed = await TestHelpers.eventually { await catalog.getLastVolume() != nil }
        #expect(committed)
        // Give a leaked first commit time to land.
        try? await Task.sleep(nanoseconds: 250_000_000) // sub-allow fixed sleep: quiet period
        #expect(await catalog.setVolumeCallCount == 1, "Only the newest slider value should be committed")
        #expect(await catalog.lastVolume == 0.2)
    }

    @Test("Cleanup calls stop exactly once")
    func cleanupCallsStop() async {
        let catalog = MockAudioCatalog()
        let vm = AudioMixerViewModel(audioSessionCatalog: catalog)
        vm.cleanup()
        let stopped = await TestHelpers.eventually { await catalog.getStopCallCount() == 1 }
        #expect(stopped)
        #expect(await catalog.getStopCallCount() == 1)
    }

    @Test("Cleanup is idempotent: stop called only once even if cleanup called twice")
    func cleanupIdempotent() async {
        let catalog = MockAudioCatalog()
        let vm = AudioMixerViewModel(audioSessionCatalog: catalog)
        vm.cleanup()
        vm.cleanup()
        let stopped = await TestHelpers.eventually { await catalog.getStopCallCount() >= 1 }
        #expect(stopped)
        #expect(await catalog.getStopCallCount() == 1)
    }
}
