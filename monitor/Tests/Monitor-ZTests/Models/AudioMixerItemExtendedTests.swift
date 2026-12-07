import Testing

@Suite("AudioMixerItem Extended Tests")
struct AudioMixerItemExtendedTests {
    @Test("isDefaultVolume within threshold")
    func defaultVolumeThreshold() {
        var item = makeItem(volume: 1.0)
        #expect(item.isDefaultVolume == true)
        item = makeItem(volume: 1.004)
        #expect(item.isDefaultVolume == true)
        item = makeItem(volume: 0.996)
        #expect(item.isDefaultVolume == true)
        item = makeItem(volume: 0.99)
        #expect(item.isDefaultVolume == false)
        item = makeItem(volume: 1.01)
        #expect(item.isDefaultVolume == false)
    }

    @Test("displayTitle for browser tabs")
    func displayTitleBrowser() {
        var tab = makeItem(kind: .browserTab, title: "YouTube", bundleID: "com.apple.Safari")
        #expect(tab.displayTitle == "Safari")
        tab = makeItem(kind: .browserTab, title: "YouTube", bundleID: "com.google.Chrome")
        #expect(tab.displayTitle == "Chrome")
        tab = makeItem(kind: .browserTab, title: "YouTube", bundleID: "com.google.Chrome.canary")
        #expect(tab.displayTitle == "Chrome Canary")
        tab = makeItem(kind: .browserTab, title: "YouTube", bundleID: "com.microsoft.edgemac")
        #expect(tab.displayTitle == "Edge")
        tab = makeItem(kind: .browserTab, title: "YouTube", bundleID: "com.brave.Browser")
        #expect(tab.displayTitle == "Brave")
        tab = makeItem(kind: .browserTab, title: "YouTube", bundleID: "company.thebrowser.Browser")
        #expect(tab.displayTitle == "Arc")
        tab = makeItem(kind: .browserTab, title: "YouTube", bundleID: "com.vivaldi.Vivaldi")
        #expect(tab.displayTitle == "Vivaldi")
        tab = makeItem(kind: .browserTab, title: "YouTube", bundleID: "com.operasoftware.Opera")
        #expect(tab.displayTitle == "Opera")
        tab = makeItem(kind: .browserTab, title: "YouTube", bundleID: "net.imput.helium")
        #expect(tab.displayTitle == "Helium")
        tab = makeItem(kind: .browserTab, title: "YouTube", bundleID: "org.chromium.Chromium")
        #expect(tab.displayTitle == "Chromium")
        tab = makeItem(kind: .browserTab, title: "YouTube", bundleID: "com.example.unknownbrowser")
        #expect(tab.displayTitle == "Trình duyệt") // unknown bundle id -> generic fallback
    }

    @Test("displayTitle for app")
    func displayTitleApp() {
        let app = makeItem(kind: .app, title: "Spotify", bundleID: "com.spotify.client")
        #expect(app.displayTitle == "Spotify")
    }

    private func makeItem(
        volume: Double = 1.0,
        kind: AudioMixerTargetKind = .app,
        title: String = "Test",
        bundleID: String? = nil
    ) -> AudioMixerItem {
        AudioMixerItem(
            id: "test",
            kind: kind,
            processID: 123,
            bundleIdentifier: bundleID,
            title: title,
            subtitle: "sub",
            isAudible: true,
            canSetVolume: true,
            volume: volume,
            maxVolume: 2.0,
            audioObjectIDs: [1]
        )
    }
}

@Suite("NetTrafficStat Tests")
struct NetTrafficStatTests {
    @Test("Initial stat has no previous")
    func initialNoPrevious() {
        let stat = NetTrafficStat()
        #expect(stat.hasPrevious == false)
        #expect(stat.inBytesPerSec == 0)
        #expect(stat.outBytesPerSec == 0)
    }

    @Test("SpeedUnit identifiers")
    func speedUnits() {
        #expect(SpeedUnit.auto.displayName == "Tự động")
        #expect(SpeedUnit.kb.rawValue == "KB/s")
    }

    @Test("NetSpeedUpdateInterval display names")
    func intervals() {
        #expect(NetSpeedUpdateInterval.oneSecond.displayName == "1s")
        #expect(NetSpeedUpdateInterval.thirtySeconds.rawValue == 30)
        // Backward compat aliases
        #expect(NetSpeedUpdateInterval.Sec1 == .oneSecond)
        #expect(NetSpeedUpdateInterval.Sec2 == .twoSeconds)
    }
}
