import AppKit
import Foundation

/// Abstraction over BrowserAudioController so AudioSessionCatalog can be tested
/// without NSWorkspace or real AppleScript calls.
protocol BrowserAudioControlling: Sendable {
    func audibleTabs(matching audibleProcessIDs: Set<pid_t>) async -> [BrowserAudioTab]
    func setVolume(_ volume: Double, for tab: BrowserAudioTab) async -> Bool
}

final class BrowserAudioController: Sendable {
    private let scriptRunner: AppleScriptRunning
    /// Async so the live default can hop to the main actor: NSWorkspace.runningApplications is AppKit state.
    private let isApplicationRunning: @Sendable (String) async -> Bool

    init(
        scriptRunner: AppleScriptRunning = InProcessAppleScriptRunner(),
        isApplicationRunning: @escaping @Sendable (String) async -> Bool = { bundleID in
            await MainActor.run {
                NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
            }
        }
    ) {
        self.scriptRunner = scriptRunner
        self.isApplicationRunning = isApplicationRunning
    }

    func audibleTabs(matching audibleProcessIDs: Set<pid_t>) async -> [BrowserAudioTab] {
        let safariRunning = await isApplicationRunning("com.apple.Safari")
        let chromeRunning = await isApplicationRunning("com.google.Chrome")

        async let safari = safariRunning ? safariTabs(matching: audibleProcessIDs) : []
        async let chrome = chromeRunning ? chromeTabs(matching: audibleProcessIDs) : []
        return await safari + chrome
    }

    func setVolume(_ volume: Double, for tab: BrowserAudioTab) async -> Bool {
        // Reject NaN and infinite values before they reach script generation.
        guard volume.isFinite else { return false }
        return switch tab.browserName {
        case "Safari":
            await setSafariVolume(volume, windowIndex: tab.windowIndex, tabIndex: tab.tabIndex)
        case "Google Chrome":
            await setChromeVolume(volume, windowIndex: tab.windowIndex, tabIndex: tab.tabIndex)
        default:
            false
        }
    }

    private func safariTabs(matching audibleProcessIDs: Set<pid_t>) async -> [BrowserAudioTab] {
        await tabs(from: run(script: BrowserAudioScripts.safariScanScript()), browserName: "Safari")
            .filter { tab in
                tab.isAudible || tab.processID.map { audibleProcessIDs.contains($0) } == true
            }
    }

    private func chromeTabs(matching audibleProcessIDs: Set<pid_t>) async -> [BrowserAudioTab] {
        await tabs(from: run(script: BrowserAudioScripts.chromeScanScript()), browserName: "Google Chrome")
            .filter { tab in
                tab.isAudible || tab.processID.map { audibleProcessIDs.contains($0) } == true
            }
    }

    private func setSafariVolume(_ volume: Double, windowIndex: Int, tabIndex: Int) async -> Bool {
        await run(script: """
        tell application "Safari"
            do JavaScript "\(BrowserAudioScripts
            .setMediaVolumeJavaScript(volume: volume))" in tab \(tabIndex) of window \(windowIndex)
        end tell
        """) != nil
    }

    private func setChromeVolume(_ volume: Double, windowIndex: Int, tabIndex: Int) async -> Bool {
        await run(script: """
        tell application "Google Chrome"
            execute javascript "\(BrowserAudioScripts
            .setMediaVolumeJavaScript(volume: volume))" in tab \(tabIndex) of window \(windowIndex)
        end tell
        """) != nil
    }

    private func run(script: String) async -> String? {
        let runner = scriptRunner
        return await Task.detached(priority: .userInitiated) {
            do {
                return try runner.run(script: script)
            } catch {
                logger.warning("Browser audio AppleScript failed: \(error.localizedDescription)")
                return nil
            }
        }.value
    }

    private func tabs(from output: String?, browserName: String) -> [BrowserAudioTab] {
        output?
            .split(separator: "\n")
            .compactMap { BrowserAudioTab(line: String($0), browserName: browserName) } ?? []
    }
}

extension BrowserAudioController: BrowserAudioControlling {}
