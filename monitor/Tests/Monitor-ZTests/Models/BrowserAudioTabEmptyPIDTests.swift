import Testing

/// B2 regression tests: BrowserAudioTab with empty / missing PID field.
@Suite("BrowserAudioTab Empty PID Tests")
struct BrowserAudioTabEmptyPIDTests {
    // MARK: - Parsing

    @Test("Empty PID field parses to nil processID")
    func emptyPIDFieldParsesToNil() {
        // Safari scan now emits "" when `pid of tabRef` fails.
        let line = "1\t2\t\tSong Title\t3\t1\thttps://example.com"
        let tab = BrowserAudioTab(line: line, browserName: "Safari")
        #expect(tab != nil)
        #expect(tab?.processID == nil)
        #expect(tab?.windowIndex == 1)
        #expect(tab?.tabIndex == 2)
        #expect(tab?.title == "Song Title")
    }

    @Test("Non-numeric PID field parses to nil processID")
    func nonNumericPIDParsesToNil() {
        let line = "1\t2\tnotanumber\tSafari Tab\t2\t1\thttps://safari.example.com"
        let tab = BrowserAudioTab(line: line, browserName: "Safari")
        #expect(tab != nil)
        #expect(tab?.processID == nil)
    }

    // MARK: - Audibility with nil PID

    @Test("Safari tab with nil PID and audible media is audible")
    func safariTabNilPIDAudibleMedia() {
        let line = "1\t2\t\tMusic Tab\t2\t1\thttps://music.example.com"
        let tab = BrowserAudioTab(line: line, browserName: "Safari")
        #expect(tab?.processID == nil)
        #expect(tab?.isAudible == true)
    }

    @Test("Safari tab with nil PID and no audible media is not audible")
    func safariTabNilPIDNoAudibleMedia() {
        let line = "1\t2\t\tStatic Tab\t2\t0\thttps://static.example.com"
        let tab = BrowserAudioTab(line: line, browserName: "Safari")
        #expect(tab?.processID == nil)
        #expect(tab?.isAudible == false)
    }

    @Test("Safari tab with nil PID can still set volume if media present")
    func safariTabNilPIDCanSetVolume() {
        let line = "1\t3\t\tVideo Tab\t1\t1\thttps://video.example.com"
        let tab = BrowserAudioTab(line: line, browserName: "Safari")
        #expect(tab?.processID == nil)
        #expect(tab?.canSetVolume == true)
    }

    // MARK: - ID stability

    @Test("ID is based on window/tab index, not PID")
    func idDoesNotUsePID() {
        let lineWithPID = "2\t3\t9999\tTab\t1\t1\thttps://example.com"
        let lineNoPID = "2\t3\t\tTab\t1\t1\thttps://example.com"
        let tabWithPID = BrowserAudioTab(line: lineWithPID, browserName: "Safari")
        let tabNoPID = BrowserAudioTab(line: lineNoPID, browserName: "Safari")
        #expect(tabWithPID?.id == tabNoPID?.id)
    }

    // MARK: - Chrome still emits empty PID

    @Test("Chrome empty PID field parses correctly")
    func chromeEmptyPID() {
        // Chrome script already emits "" for the PID column.
        let line = "1\t1\t\tGoogle\t0\t0\thttps://google.com"
        let tab = BrowserAudioTab(line: line, browserName: "Google Chrome")
        #expect(tab != nil)
        #expect(tab?.processID == nil)
        #expect(tab?.browserName == "Google Chrome")
    }
}
