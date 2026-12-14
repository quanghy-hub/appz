import Foundation

enum BrowserAudioScripts {
    private static let javaScriptNumberLocale = Locale(identifier: "en_US_POSIX")

    static func setMediaVolumeJavaScript(volume: Double) -> String {
        let clamped = min(max(volume, 0), 1)
        let volumeText = String(format: "%.3f", locale: javaScriptNumberLocale, clamped)
        return """
        (() => { const volume = \(
            volumeText
        ); document.querySelectorAll('video,audio').forEach((media) => { media.volume = volume; }); return true; })();
        """.appleScriptEscaped()
    }

    static func safariScanScript() -> String {
        scanScript(for: .safari)
    }

    static func chromeScanScript() -> String {
        scanScript(for: .chrome)
    }

    /// One scan template for both browsers. Safari differs only in: the tab title property
    /// (`name` vs `title`), the JavaScript verb (`do JavaScript` vs `execute javascript`),
    /// and a readable tab PID (Chrome tabs report no PID, so the column is an empty literal).
    static func scanScript(for target: BrowserTarget) -> String {
        let titleProperty = target == .safari ? "name" : "title"
        let javaScriptVerb = target == .safari ? "do JavaScript" : "execute javascript"
        let pidBlock = target == .safari
            ? """
            try
                set tabPID to (pid of tabRef) as text
            on error
                set tabPID to ""
            end try
            """
            : ""
        let pidColumn = target == .safari ? "tabPID" : "\"\""
        return """
        set outputLines to {}
        tell application "\(target.applicationName)"
            repeat with windowIndex from 1 to count of windows
                repeat with tabIndex from 1 to count of tabs of window windowIndex
                    set tabRef to tab tabIndex of window windowIndex
                    set tabTitle to my cleanText(\(titleProperty) of tabRef)
        \(pidBlock)
                    set tabURL to my cleanText(URL of tabRef)
                    try
                        set mediaInfo to \(javaScriptVerb) "\(scanMediaJavaScript())" in tabRef
                    on error
                        set mediaInfo to "0" & tab & "0"
                    end try
                    set end of outputLines to ((windowIndex as text) & tab & (tabIndex as text) & tab & \(pidColumn) & tab & tabTitle & tab & mediaInfo & tab & tabURL)
                end repeat
            end repeat
        end tell
        return my joinLines(outputLines)
        \(sharedAppleScriptHandlers)
        """
    }

    private static func scanMediaJavaScript() -> String {
        """
        (() => { const media = Array.from(document.querySelectorAll('video,audio')); const audible = media.filter((item) => !item.paused && !item.muted).length; return `${media.length}\\t${audible}`; })();
        """.appleScriptEscaped()
    }

    private static let sharedAppleScriptHandlers = """

    on cleanText(valueText)
        set AppleScript's text item delimiters to {tab, linefeed, return}
        set parts to text items of (valueText as text)
        set AppleScript's text item delimiters to " "
        return parts as text
    end cleanText

    on joinLines(valuesList)
        set AppleScript's text item delimiters to linefeed
        set joinedText to valuesList as text
        set AppleScript's text item delimiters to ""
        return joinedText
    end joinLines
    """
}

/// Escapes text for embedding inside an AppleScript string literal.
/// Internal (not private) so tests can assert the exact escaped output.
extension String {
    func appleScriptEscaped() -> String {
        replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
    }
}
