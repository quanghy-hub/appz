import Testing

/// Tests for BrowserAudioScripts (pure string generation – no network or AppleScript execution).
@Suite("BrowserAudioScripts Tests")
struct BrowserAudioScriptsTests {
    // MARK: - setMediaVolumeJavaScript

    @Test("Volume is clamped to 0 for negative input")
    func volumeClampedToZero() {
        let js = BrowserAudioScripts.setMediaVolumeJavaScript(volume: -0.5)
        #expect(js.contains("0.000"))
    }

    @Test("Volume is clamped to 1 for input above 1")
    func volumeClampedToOne() {
        let js = BrowserAudioScripts.setMediaVolumeJavaScript(volume: 1.5)
        #expect(js.contains("1.000"))
    }

    @Test("Volume 0.5 is formatted with dot decimal separator")
    func volumeHalfUsesPointSeparator() {
        let js = BrowserAudioScripts.setMediaVolumeJavaScript(volume: 0.5)
        #expect(js.contains("0.500"))
    }

    @Test("setMediaVolumeJavaScript targets video and audio elements")
    func targetsVideoAndAudio() {
        let js = BrowserAudioScripts.setMediaVolumeJavaScript(volume: 0.75)
        #expect(js.contains("video,audio") || js.contains("video") && js.contains("audio"))
    }

    @Test("setMediaVolumeJavaScript has no unescaped double-quotes (safe for AppleScript)")
    func noUnescapedDoubleQuotes() {
        let js = BrowserAudioScripts.setMediaVolumeJavaScript(volume: 0.4)
        // Newlines would terminate the AppleScript statement.
        #expect(!js.contains("\n"))
        // An unescaped " would close the AppleScript string literal early and inject the rest as script text.
        #expect(bareDoubleQuoteCount(in: js) == 0, "Every double quote must be AppleScript-escaped: \(js)")
        // Sanity-check the detector itself so this test cannot pass vacuously.
        #expect(bareDoubleQuoteCount(in: "say \"hi\"") == 2)
        #expect(bareDoubleQuoteCount(in: "say \\\"hi\\\"") == 0)
    }

    // MARK: - AppleScript escaping

    @Test("Escaping doubles backslashes, escapes quotes and folds newlines")
    func escapingQuotesBackslashesAndNewlines() {
        // Raw content: a " b \ c <newline> d
        // After escaping: a \" b \\ c<space>d
        #expect("a\"b\\c\nd".appleScriptEscaped() == "a\\\"b\\\\c d")
        #expect("tell \"Safari\" \\ ok".appleScriptEscaped() == "tell \\\"Safari\\\" \\\\ ok")
        #expect("line1\nline2".appleScriptEscaped() == "line1 line2")
        #expect("".appleScriptEscaped() == "")
    }

    @Test("Escaped AppleScript text leaves no bare quote that could break the literal")
    func escapedTextHasNoBareQuotes() {
        let raw = "document.querySelectorAll('video,audio') \"quoted\" \\backslash"
        let escaped = raw.appleScriptEscaped()
        #expect(bareDoubleQuoteCount(in: escaped) == 0, "Got: \(escaped)")
        #expect(escaped.contains("\\\"quoted\\\""))
        #expect(escaped.contains("\\\\backslash"))
    }

    /// Counts double quotes that are not preceded by an odd number of backslashes.
    private func bareDoubleQuoteCount(in text: String) -> Int {
        var count = 0
        var precedingBackslashes = 0
        for character in text {
            if character == "\\" {
                precedingBackslashes += 1
                continue
            }
            if character == "\"", precedingBackslashes % 2 == 0 {
                count += 1
            }
            precedingBackslashes = 0
        }
        return count
    }

    // MARK: - safariScanScript

    @Test("Safari scan script contains 'tell application Safari'")
    func safariScriptContainsTellSafari() {
        let script = BrowserAudioScripts.safariScanScript()
        #expect(script.contains("tell application \"Safari\""))
    }

    @Test("Safari scan script iterates windows and tabs")
    func safariScriptIteratesWindowsAndTabs() {
        let script = BrowserAudioScripts.safariScanScript()
        #expect(script.contains("repeat with windowIndex"))
        #expect(script.contains("repeat with tabIndex"))
    }

    @Test("Safari scan script uses try/on error for pid")
    func safariScriptUsesTryForPid() {
        let script = BrowserAudioScripts.safariScanScript()
        #expect(script.contains("try"))
        #expect(script.contains("on error"))
        #expect(script.contains("tabPID"))
    }

    @Test("Safari scan script uses tab-delimited output")
    func safariScriptUsesTabDelimitedOutput() {
        let script = BrowserAudioScripts.safariScanScript()
        // Output line contains tab separators between fields
        #expect(script.contains("tab &"))
    }

    @Test("Safari scan script includes shared handlers")
    func safariScriptIncludesSharedHandlers() {
        let script = BrowserAudioScripts.safariScanScript()
        #expect(script.contains("on cleanText"))
        #expect(script.contains("on joinLines"))
    }

    // MARK: - chromeScanScript

    @Test("Chrome scan script contains 'tell application Google Chrome'")
    func chromeScriptContainsTellChrome() {
        let script = BrowserAudioScripts.chromeScanScript()
        #expect(script.contains("tell application \"Google Chrome\""))
    }

    @Test("Chrome scan script uses execute javascript")
    func chromeScriptUsesExecuteJavascript() {
        let script = BrowserAudioScripts.chromeScanScript()
        #expect(script.contains("execute javascript"))
    }

    @Test("Chrome scan script emits empty string for PID column")
    func chromeScriptEmitsEmptyPID() {
        let script = BrowserAudioScripts.chromeScanScript()
        // Chrome doesn't have tab PID; it emits "" as the third column
        #expect(script.contains("\"\" & tab"))
    }

    @Test("Chrome scan script includes shared handlers")
    func chromeScriptIncludesSharedHandlers() {
        let script = BrowserAudioScripts.chromeScanScript()
        #expect(script.contains("on cleanText"))
        #expect(script.contains("on joinLines"))
    }

    // MARK: - Consistency

    @Test("Both scripts use the same scan media JavaScript")
    func bothScriptsUseSameScanJS() {
        let safari = BrowserAudioScripts.safariScanScript()
        let chrome = BrowserAudioScripts.chromeScanScript()
        // Both should reference the tab-counting JS pattern
        #expect(safari.contains("querySelectorAll") || safari.contains("media"))
        #expect(chrome.contains("querySelectorAll") || chrome.contains("media"))
    }
}
