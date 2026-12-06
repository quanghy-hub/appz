import Foundation
import Testing

// MARK: - BrowserAudioController Tests

@Suite("BrowserAudioController Tests")
struct BrowserAudioControllerTests {
    // MARK: - Helpers

    /// Creates a tab line in the format used by the scan scripts:
    /// windowIndex \t tabIndex \t pid \t title \t mediaCount \t audibleCount \t url
    private func tabLine(
        window: Int = 1,
        tab: Int = 1,
        pid: String = "1234",
        title: String = "Test Tab",
        mediaCount: Int = 1,
        audibleCount: Int = 1,
        url: String = "https://example.com"
    ) -> String {
        "\(window)\t\(tab)\t\(pid)\t\(title)\t\(mediaCount)\t\(audibleCount)\t\(url)"
    }

    // MARK: - I2a(1): Non-running browser is never scripted

    @Test("Safari not running: no script is executed")
    func safariNotRunningNoScript() async {
        let runner = MockAppleScriptRunner()
        let controller = BrowserAudioController(
            scriptRunner: runner,
            isApplicationRunning: { _ in false }
        )
        let tabs = await controller.audibleTabs(matching: [])
        #expect(tabs.isEmpty)
        #expect(runner.invokedScripts.isEmpty, "No scripts should run when browsers are not running")
    }

    @Test("Chrome not running: no script is executed")
    func chromeNotRunningNoScript() async {
        let runner = MockAppleScriptRunner()
        let controller = BrowserAudioController(
            scriptRunner: runner,
            isApplicationRunning: { _ in false }
        )
        let tabs = await controller.audibleTabs(matching: [])
        #expect(tabs.isEmpty)
        #expect(runner.invokedScripts.isEmpty)
    }

    @Test("Only Safari running: only Safari script is executed")
    func onlySafariRunningOnlySafariScripted() async {
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success(tabLine())
        let controller = BrowserAudioController(
            scriptRunner: runner,
            isApplicationRunning: { bundleID in bundleID == "com.apple.Safari" }
        )
        _ = await controller.audibleTabs(matching: [])
        let scripts = runner.invokedScripts
        #expect(scripts.count == 1)
        #expect(scripts[0].contains("Safari"), "Should only run Safari script")
        #expect(!scripts[0].contains("Google Chrome"))
    }

    @Test("Only Chrome running: only Chrome script is executed")
    func onlyChromeRunningOnlyChromeScripted() async {
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success(tabLine())
        let controller = BrowserAudioController(
            scriptRunner: runner,
            isApplicationRunning: { bundleID in bundleID == "com.google.Chrome" }
        )
        _ = await controller.audibleTabs(matching: [])
        let scripts = runner.invokedScripts
        #expect(scripts.count == 1)
        #expect(scripts[0].contains("Google Chrome"), "Should only run Chrome script")
        #expect(!scripts[0].lowercased().contains("\"safari\""))
    }

    // MARK: - I2a(2): Parse scan output into BrowserAudioTab values

    @Test("Safari scan output is parsed into BrowserAudioTab values")
    func safariScanOutputParsedCorrectly() async {
        let line = tabLine(
            window: 2,
            tab: 3,
            pid: "5678",
            title: "My Song",
            mediaCount: 2,
            audibleCount: 1,
            url: "https://music.com"
        )
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success(line)
        let controller = BrowserAudioController(
            scriptRunner: runner,
            isApplicationRunning: { bundleID in bundleID == "com.apple.Safari" }
        )
        let tabs = await controller.audibleTabs(matching: [])
        #expect(tabs.count == 1)
        let tab = tabs[0]
        #expect(tab.browserName == "Safari")
        #expect(tab.windowIndex == 2)
        #expect(tab.tabIndex == 3)
        #expect(tab.processID == 5678)
        #expect(tab.title == "My Song")
        #expect(tab.mediaElementCount == 2)
        #expect(tab.audibleMediaElementCount == 1)
        #expect(tab.url == "https://music.com")
    }

    @Test("Chrome scan output is parsed into BrowserAudioTab values")
    func chromeScanOutputParsedCorrectly() async {
        // Chrome emits empty string for PID column
        let line = tabLine(
            window: 1,
            tab: 2,
            pid: "",
            title: "Video",
            mediaCount: 1,
            audibleCount: 1,
            url: "https://youtube.com"
        )
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success(line)
        let controller = BrowserAudioController(
            scriptRunner: runner,
            isApplicationRunning: { bundleID in bundleID == "com.google.Chrome" }
        )
        let tabs = await controller.audibleTabs(matching: [])
        #expect(tabs.count == 1)
        let tab = tabs[0]
        #expect(tab.browserName == "Google Chrome")
        #expect(tab.processID == nil, "Chrome PID column is empty so processID should be nil")
    }

    @Test("Malformed lines in scan output are skipped")
    func malformedLinesSkipped() async {
        // Mix of a valid line, a malformed line (too few fields), and another valid line
        let validLine1 = tabLine(
            window: 1,
            tab: 1,
            pid: "100",
            title: "Tab1",
            mediaCount: 1,
            audibleCount: 1,
            url: "https://a.com"
        )
        let malformedLine = "1\t2\t100\tBadLine" // only 4 fields
        let validLine2 = tabLine(
            window: 1,
            tab: 3,
            pid: "200",
            title: "Tab3",
            mediaCount: 1,
            audibleCount: 1,
            url: "https://b.com"
        )
        let output = [validLine1, malformedLine, validLine2].joined(separator: "\n")

        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success(output)
        let controller = BrowserAudioController(
            scriptRunner: runner,
            isApplicationRunning: { bundleID in bundleID == "com.apple.Safari" }
        )
        let tabs = await controller.audibleTabs(matching: [])
        #expect(tabs.count == 2, "Malformed line should be skipped")
        #expect(tabs[0].tabIndex == 1)
        #expect(tabs[1].tabIndex == 3)
    }

    // MARK: - I2a(3): audibleTabs(matching:) filtering

    @Test("Tab with matching pid in audibleProcessIDs is included even if not audible")
    func tabWithMatchingPIDIncluded() async {
        let line = tabLine(
            window: 1,
            tab: 1,
            pid: "9999",
            title: "Playing",
            mediaCount: 1,
            audibleCount: 0,
            url: "https://x.com"
        )
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success(line)
        let controller = BrowserAudioController(
            scriptRunner: runner,
            isApplicationRunning: { bundleID in bundleID == "com.apple.Safari" }
        )
        let tabs = await controller.audibleTabs(matching: [9999])
        #expect(tabs.count == 1, "Tab with matching PID should be included even without audible media flag")
    }

    @Test("Tab with no matching pid and not audible is excluded")
    func tabWithNoMatchingPIDExcluded() async {
        let line = tabLine(
            window: 1,
            tab: 1,
            pid: "9999",
            title: "Silent",
            mediaCount: 1,
            audibleCount: 0,
            url: "https://x.com"
        )
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success(line)
        let controller = BrowserAudioController(
            scriptRunner: runner,
            isApplicationRunning: { bundleID in bundleID == "com.apple.Safari" }
        )
        let tabs = await controller.audibleTabs(matching: [1111])
        #expect(tabs.isEmpty, "Tab with non-matching PID and no audible media should be excluded")
    }

    @Test("Tab with empty pid and audible media is included")
    func tabWithEmptyPIDAudibleIncluded() async {
        // Chrome format: empty PID, audible media
        let line = tabLine(
            window: 1,
            tab: 1,
            pid: "",
            title: "Video",
            mediaCount: 1,
            audibleCount: 1,
            url: "https://yt.com"
        )
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success(line)
        let controller = BrowserAudioController(
            scriptRunner: runner,
            isApplicationRunning: { bundleID in bundleID == "com.google.Chrome" }
        )
        let tabs = await controller.audibleTabs(matching: [])
        #expect(tabs.count == 1, "Tab with empty pid but audible media should be included")
    }

    @Test("Tab with empty pid and no audible media is excluded")
    func tabWithEmptyPIDNotAudibleExcluded() async {
        let line = tabLine(
            window: 1,
            tab: 1,
            pid: "",
            title: "Silent",
            mediaCount: 1,
            audibleCount: 0,
            url: "https://x.com"
        )
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success(line)
        let controller = BrowserAudioController(
            scriptRunner: runner,
            isApplicationRunning: { bundleID in bundleID == "com.google.Chrome" }
        )
        let tabs = await controller.audibleTabs(matching: [])
        #expect(tabs.isEmpty, "Tab with empty pid and no audible media should be excluded")
    }

    // MARK: - I2a(4): Runner that throws gives empty list and no crash

    @Test("Runner that throws returns empty tab list")
    func runnerThrowsReturnsEmptyList() async {
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .failure(NSError(
            domain: "TestError",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Script failed"]
        ))
        let controller = BrowserAudioController(
            scriptRunner: runner,
            isApplicationRunning: { _ in true }
        )
        let tabs = await controller.audibleTabs(matching: [])
        #expect(tabs.isEmpty, "Throwing runner should return empty list without crashing")
    }

    // MARK: - I2a(5): setVolume runs the right script and returns true/false

    @Test("setVolume for Safari runs Safari script addressing correct window/tab")
    func setVolumeSafariRunsCorrectScript() async throws {
        let tab = try #require(BrowserAudioTab(
            line: tabLine(
                window: 3,
                tab: 2,
                pid: "100",
                title: "Tab",
                mediaCount: 1,
                audibleCount: 1,
                url: "https://x.com"
            ),
            browserName: "Safari"
        ))
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success("true")
        let controller = BrowserAudioController(scriptRunner: runner, isApplicationRunning: { _ in false })
        let success = await controller.setVolume(0.5, for: tab)
        #expect(success == true)
        let script = runner.invokedScripts.last ?? ""
        #expect(script.contains("Safari"))
        #expect(script.contains("tab 2 of window 3"))
        #expect(script.contains("0.500"))
    }

    @Test("setVolume for Chrome runs Chrome script addressing correct window/tab")
    func setVolumeChromeRunsCorrectScript() async throws {
        let tab = try #require(BrowserAudioTab(
            line: tabLine(
                window: 1,
                tab: 4,
                pid: "",
                title: "Tab",
                mediaCount: 1,
                audibleCount: 1,
                url: "https://yt.com"
            ),
            browserName: "Google Chrome"
        ))
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success("true")
        let controller = BrowserAudioController(scriptRunner: runner, isApplicationRunning: { _ in false })
        let success = await controller.setVolume(0.8, for: tab)
        #expect(success == true)
        let script = runner.invokedScripts.last ?? ""
        #expect(script.contains("Google Chrome"))
        #expect(script.contains("tab 4 of window 1"))
        #expect(script.contains("0.800"))
    }

    @Test("setVolume returns false when runner throws")
    func setVolumeReturnsFalseOnError() async throws {
        let tab = try #require(BrowserAudioTab(
            line: tabLine(
                window: 1,
                tab: 1,
                pid: "100",
                title: "Tab",
                mediaCount: 1,
                audibleCount: 1,
                url: "https://x.com"
            ),
            browserName: "Safari"
        ))
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .failure(NSError(domain: "TestError", code: 2, userInfo: nil))
        let controller = BrowserAudioController(scriptRunner: runner, isApplicationRunning: { _ in false })
        let success = await controller.setVolume(0.5, for: tab)
        #expect(success == false, "setVolume should return false when runner throws")
    }

    @Test("setVolume returns false for unknown browser name")
    func setVolumeReturnsFalseForUnknownBrowser() async throws {
        let tab = try #require(BrowserAudioTab(
            line: tabLine(
                window: 1,
                tab: 1,
                pid: "100",
                title: "Tab",
                mediaCount: 1,
                audibleCount: 1,
                url: "https://x.com"
            ),
            browserName: "Firefox"
        ))
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success("true")
        let controller = BrowserAudioController(scriptRunner: runner, isApplicationRunning: { _ in false })
        let success = await controller.setVolume(0.5, for: tab)
        #expect(success == false, "setVolume should return false for unsupported browser")
    }

    @Test("setVolume clamps volume below 0 to 0")
    func setVolumeClampsBelowZero() async throws {
        let tab = try #require(BrowserAudioTab(
            line: tabLine(
                window: 1,
                tab: 1,
                pid: "100",
                title: "Tab",
                mediaCount: 1,
                audibleCount: 1,
                url: "https://x.com"
            ),
            browserName: "Safari"
        ))
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success("true")
        let controller = BrowserAudioController(scriptRunner: runner, isApplicationRunning: { _ in false })
        let success = await controller.setVolume(-0.5, for: tab)
        #expect(success == true)
        let script = runner.invokedScripts.last ?? ""
        #expect(script.contains("0.000"), "Volume below 0 should be clamped to 0.000")
        #expect(!script.contains("-"), "Negative values should not appear in script")
    }

    @Test("setVolume clamps volume above 1 to 1")
    func setVolumeClampsAboveOne() async throws {
        let tab = try #require(BrowserAudioTab(
            line: tabLine(
                window: 1,
                tab: 1,
                pid: "100",
                title: "Tab",
                mediaCount: 1,
                audibleCount: 1,
                url: "https://x.com"
            ),
            browserName: "Safari"
        ))
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success("true")
        let controller = BrowserAudioController(scriptRunner: runner, isApplicationRunning: { _ in false })
        let success = await controller.setVolume(1.5, for: tab)
        #expect(success == true)
        let script = runner.invokedScripts.last ?? ""
        #expect(script.contains("1.000"), "Volume above 1 should be clamped to 1.000")
    }

    // MARK: - I2a(6): NaN volume is clamped without producing an invalid script

    @Test("setVolume with NaN is rejected and returns false without running any script")
    func setVolumeNaNIsRejected() async throws {
        let tab = try #require(BrowserAudioTab(
            line: tabLine(
                window: 1,
                tab: 1,
                pid: "100",
                title: "Tab",
                mediaCount: 1,
                audibleCount: 1,
                url: "https://x.com"
            ),
            browserName: "Safari"
        ))
        let runner = MockAppleScriptRunner()
        runner.stubbedResult = .success("true")
        let controller = BrowserAudioController(scriptRunner: runner, isApplicationRunning: { _ in false })
        let success = await controller.setVolume(Double.nan, for: tab)
        #expect(success == false, "NaN volume must be rejected and return false")
        #expect(runner.invokedScripts.isEmpty, "No script should be run for NaN volume")
    }

    // MARK: - Both browsers running

    @Test("Both Safari and Chrome running: both scripts executed")
    func bothBrowsersRunning() async {
        let safariLine = tabLine(
            window: 1,
            tab: 1,
            pid: "111",
            title: "Safari Tab",
            mediaCount: 1,
            audibleCount: 1,
            url: "https://safari.com"
        )
        let runner = MockAppleScriptRunner()
        // Return different output per call: first call Safari, second call Chrome
        // MockAppleScriptRunner uses a single stubbedResult; we'll use audibleCount=1 so both pass the filter
        // We can't return different values per call with MockAppleScriptRunner,
        // so we return a single line that's valid for both parsers.
        runner.stubbedResult = .success(safariLine)
        let controller = BrowserAudioController(
            scriptRunner: runner,
            isApplicationRunning: { _ in true }
        )
        _ = await controller.audibleTabs(matching: [])
        // Both scripts should have been invoked
        #expect(runner.invokedScripts.count == 2)
        let combined = runner.invokedScripts.joined()
        #expect(combined.contains("Safari"))
        #expect(combined.contains("Google Chrome"))
    }
}

// MARK: - Single in-flight volume write per browser target

/// Runner that blocks the first script until the test opens the gate, recording invocation order.
final class GatedAppleScriptRunner: AppleScriptRunning, @unchecked Sendable {
    private let condition = NSCondition()
    private var gateOpen = false
    private var enteredCount = 0
    private var _scripts: [String] = []

    var scripts: [String] {
        condition.lock()
        defer { condition.unlock() }
        return _scripts
    }

    func run(script: String) throws -> String {
        condition.lock()
        enteredCount += 1
        condition.broadcast()
        while !gateOpen {
            condition.wait()
        }
        _scripts.append(script)
        condition.unlock()
        return "true"
    }

    /// Blocks until `count` scripts have entered `run` (so the write is genuinely in flight).
    @discardableResult
    func waitUntilEntered(count: Int = 1, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        condition.lock()
        defer { condition.unlock() }
        while enteredCount < count {
            guard condition.wait(until: deadline) else { return false }
        }
        return true
    }

    func open() {
        condition.lock()
        gateOpen = true
        condition.broadcast()
        condition.unlock()
    }
}

@Suite("InflightVolumeWrites Tests")
struct InflightVolumeWritesTests {
    @Test("A newer write cancels the previous write for the same target")
    func newerWriteCancelsPrevious() {
        let writes = InflightVolumeWrites()
        let first = Task<VolumeWriteOutcome, Never> {
            try? await Task.sleep(nanoseconds: 60_000_000_000) // sub-allow fixed sleep: task must stay in flight
            return .written(true)
        }
        let second = Task<VolumeWriteOutcome, Never> {
            try? await Task.sleep(nanoseconds: 60_000_000_000) // sub-allow fixed sleep: task must stay in flight
            return .written(true)
        }

        let firstID = UUID()
        let secondID = UUID()
        writes.begin(key: "Safari:1:1", id: firstID, task: first)
        writes.begin(key: "Safari:1:1", id: secondID, task: second)

        #expect(first.isCancelled, "The superseded write must be cancelled")
        #expect(!second.isCancelled, "The newest write must stay in flight")
        first.cancel()
        second.cancel()
    }

    @Test("Writes for different targets cancel independently")
    func differentTargetsIndependent() {
        let writes = InflightVolumeWrites()
        let safari = Task<VolumeWriteOutcome, Never> {
            try? await Task.sleep(nanoseconds: 60_000_000_000) // sub-allow fixed sleep: task must stay in flight
            return .written(true)
        }
        let chrome = Task<VolumeWriteOutcome, Never> {
            try? await Task.sleep(nanoseconds: 60_000_000_000) // sub-allow fixed sleep: task must stay in flight
            return .written(true)
        }

        writes.begin(key: "Safari:1:1", id: UUID(), task: safari)
        writes.begin(key: "Google Chrome:1:1", id: UUID(), task: chrome)

        #expect(!safari.isCancelled)
        #expect(!chrome.isCancelled)
        safari.cancel()
        chrome.cancel()
    }

    @Test("finish() from a stale write does not drop the newer write's slot")
    func staleFinishKeepsNewerSlot() {
        let writes = InflightVolumeWrites()
        let first = Task<VolumeWriteOutcome, Never> {
            try? await Task.sleep(nanoseconds: 60_000_000_000) // sub-allow fixed sleep: task must stay in flight
            return .written(true)
        }
        let second = Task<VolumeWriteOutcome, Never> {
            try? await Task.sleep(nanoseconds: 60_000_000_000) // sub-allow fixed sleep: task must stay in flight
            return .written(true)
        }
        let third = Task<VolumeWriteOutcome, Never> {
            try? await Task.sleep(nanoseconds: 60_000_000_000) // sub-allow fixed sleep: task must stay in flight
            return .written(true)
        }

        let firstID = UUID()
        writes.begin(key: "Safari:1:1", id: firstID, task: first)
        writes.begin(key: "Safari:1:1", id: UUID(), task: second)
        // The superseded write finishes after the newer one registered: it must not free the slot.
        writes.finish(key: "Safari:1:1", id: firstID)
        writes.begin(key: "Safari:1:1", id: UUID(), task: third)

        #expect(second.isCancelled, "Second write was still registered, so the third write must cancel it")
        #expect(!third.isCancelled)
        first.cancel()
        second.cancel()
        third.cancel()
    }
}

@Suite("BrowserAudioController Volume Write Serialisation Tests")
struct BrowserAudioControllerVolumeWriteTests {
    private func safariTab() throws -> BrowserAudioTab {
        try #require(BrowserAudioTab(
            line: "1\t1\t100\tTab\t1\t1\thttps://example.com",
            browserName: "Safari"
        ))
    }

    @Test("A superseded volume write is not reported as a failure", .timeLimit(.minutes(1)))
    func supersededWriteIsNotAFailure() async throws {
        let runner = GatedAppleScriptRunner()
        let controller = BrowserAudioController(scriptRunner: runner, isApplicationRunning: { _ in false })
        let tab = try safariTab()

        let stale = Task { await controller.setVolume(0.4, for: tab) }
        #expect(runner.waitUntilEntered(), "First write should reach the script runner")
        // Second write for the same target supersedes the first one while it is still in flight.
        let newest = Task { await controller.setVolume(0.6, for: tab) }
        runner.open()

        let staleResult = await stale.value
        let newestResult = await newest.value
        #expect(staleResult, "A superseded write must not look like a script failure (no rescan)")
        #expect(newestResult)
        // Both scripts still ran: an in-flight NSAppleScript cannot be interrupted, but only the newest
        // write owns the slot and its result is what the UI reflects.
        let scripts = runner.scripts
        #expect(scripts.count == 2)
        #expect(scripts.last?.contains("0.600") == true)
    }
}
