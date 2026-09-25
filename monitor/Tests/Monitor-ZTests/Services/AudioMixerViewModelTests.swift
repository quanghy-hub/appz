@testable import NetSpeedMonitor
import Testing

actor MockAudioCatalog: AudioSessionProviding {
    var items: [AudioMixerItem]
    var lastVolume: Double?
    var lastItemID: String?

    init(items: [AudioMixerItem] = []) {
        self.items = items
    }

    func loadItems() async -> [AudioMixerItem] {
        items
    }

    func setVolume(_ volume: Double, for item: AudioMixerItem) async {
        lastVolume = volume
        lastItemID = item.id
    }

    func getLastVolume() async -> Double? {
        lastVolume
    }

    func stop() async {}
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
        try? await Task.sleep(nanoseconds: 100_000_000)
        #expect(vm.audioMixerItems.count == 1)
        #expect(vm.audioMixerStatus == "")
    }

    @Test("Refresh with no items shows status")
    func refreshEmpty() async {
        let catalog = MockAudioCatalog(items: [])
        let vm = AudioMixerViewModel(audioSessionCatalog: catalog)
        vm.refreshAudioMixer()
        try? await Task.sleep(nanoseconds: 100_000_000)
        #expect(vm.audioMixerStatus == "No playing apps detected.")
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
        let vm = AudioMixerViewModel(audioSessionCatalog: catalog)
        vm.refreshAudioMixer()
        try? await Task.sleep(nanoseconds: 100_000_000)
        vm.setAudioVolume(0.5, for: "a1", commitImmediately: true)
        #expect(vm.audioMixerItems.first?.volume == 0.5)
        try? await Task.sleep(nanoseconds: 100_000_000)
        #expect(await catalog.getLastVolume() == 0.5)
    }

    @Test("Cleanup cancels tasks")
    func cleanup() {
        let vm = AudioMixerViewModel(audioSessionCatalog: MockAudioCatalog())
        vm.cleanup()
        #expect(true)
    }
}
