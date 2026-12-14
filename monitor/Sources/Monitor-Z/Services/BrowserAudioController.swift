import AppKit
import Foundation
import os

/// Abstraction over BrowserAudioController so AudioSessionCatalog can be tested
/// without NSWorkspace or real AppleScript calls.
protocol BrowserAudioControlling: Sendable {
    func audibleTabs(matching audibleProcessIDs: Set<pid_t>) async -> [BrowserAudioTab]
    func setVolume(_ volume: Double, for tab: BrowserAudioTab) async -> Bool
    /// Whether the most recent `audibleTabs` scan failed (or was partial) for at least one running
    /// browser, so callers must not treat its (possibly empty) result as ground truth for pruning.
    func lastScanWasPartialOrFailed() async -> Bool
}

extension BrowserAudioControlling {
    func lastScanWasPartialOrFailed() async -> Bool { false }
}

final class BrowserAudioController: Sendable {
    /// Budget for a single script execution; matches the osascript fallback timeout.
    static let scriptTimeout: TimeInterval = 8.0

    private let scriptRunner: AppleScriptRunning
    private let partialScanFailed = OSAllocatedUnfairLock(initialState: false)
    /// Async so the live default can hop to the main actor: NSWorkspace.runningApplications is AppKit state.
    private let isApplicationRunning: @Sendable (String) async -> Bool
    /// Guarantees at most one in-flight volume write per browser target.
    let volumeWrites: InflightVolumeWrites

    init(
        scriptRunner: AppleScriptRunning = InProcessAppleScriptRunner(),
        volumeWrites: InflightVolumeWrites = InflightVolumeWrites(),
        isApplicationRunning: @escaping @Sendable (String) async -> Bool = { bundleID in
            await MainActor.run {
                NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
            }
        }
    ) {
        self.scriptRunner = scriptRunner
        self.volumeWrites = volumeWrites
        self.isApplicationRunning = isApplicationRunning
    }

    func audibleTabs(matching audibleProcessIDs: Set<pid_t>) async -> [BrowserAudioTab] {
        partialScanFailed.withLock { $0 = false }
        // One helper path for every supported browser; order follows BrowserTarget.allCases.
        var collected: [BrowserAudioTab] = []
        for target in BrowserTarget.allCases where await isApplicationRunning(target.bundleIdentifier) {
            collected += await tabs(for: target, matching: audibleProcessIDs)
        }
        return collected
    }

    func lastScanWasPartialOrFailed() async -> Bool {
        partialScanFailed.withLock { $0 }
    }

    func setVolume(_ volume: Double, for tab: BrowserAudioTab) async -> Bool {
        // Reject NaN and infinite values before they reach script generation.
        guard volume.isFinite, let script = Self.volumeScript(volume: volume, for: tab) else { return false }

        // Serialize per target: a new write for the same tab cancels the previous in-flight one instead of
        // queueing one AppleScript execution per slider tick (stale writes would otherwise land out of order).
        let key = Self.writeKey(for: tab)
        let writeID = UUID()
        let runner = scriptRunner
        let timeout = Self.scriptTimeout
        let task = Task<VolumeWriteOutcome, Never> {
            await Self.write(script: script, runner: runner, timeout: timeout)
        }
        volumeWrites.begin(key: key, id: writeID, task: task)
        defer { volumeWrites.finish(key: key, id: writeID) }

        switch await task.value {
        case let .written(succeeded):
            return succeeded
        case .superseded:
            // A newer write for the same tab took over: this is not a failure, so callers do not rescan.
            return true
        }
    }

    /// Runs a volume script and maps its outcome, treating cancellation as "superseded" rather than an error.
    private static func write(
        script: String,
        runner: AppleScriptRunning,
        timeout: TimeInterval
    ) async -> VolumeWriteOutcome {
        do {
            let result = try await runner.runAsync(script: script, timeout: timeout)
            // The volume script returns false without touching anything when the tab at the
            // addressed window/tab no longer matches the scanned URL/title (tab moved/closed).
            let refused = result.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "false"
            return .written(!refused)
        } catch is CancellationError {
            logger.info("Browser audio volume write superseded by a newer write")
            return .superseded
        } catch {
            logger.warning("Browser audio AppleScript failed: \(error.localizedDescription)")
            return .written(false)
        }
    }

    private static func volumeScript(volume: Double, for tab: BrowserAudioTab) -> String? {
        guard let target = BrowserTarget(browserName: tab.browserName) else { return nil }
        let javaScript = BrowserAudioScripts.setMediaVolumeJavaScript(volume: volume)
        let verb = target == .safari ? "do JavaScript" : "execute javascript"
        let titleProperty = target == .safari ? "name" : "title"
        // Verify tab identity before writing: tabs reorder/close between scan and write, and the
        // window/tab indexes alone would then hit the wrong tab. Abort (return false, no JS run)
        // when the addressed tab's URL/title no longer match the scanned ones. Expectations that
        // are empty (or the parser's unnamed placeholder) are not checked.
        let expectedURL = tab.url.appleScriptEscaped()
        let expectedTitle = tab.title.appleScriptEscaped()
        return """
        tell application "\(target.applicationName)"
            set verifyTab to tab \(tab.tabIndex) of window \(tab.windowIndex)
            if "\(expectedURL)" is not "" and (my cleanText(URL of verifyTab) is not "\(expectedURL)") then return false
            if "\(expectedTitle)" is not "" and "\(expectedTitle)" is not "Thẻ không tên" and (my cleanText(\(titleProperty) of verifyTab) is not "\(expectedTitle)") then return false
            \(verb) "\(javaScript)" in verifyTab
            return true
        end tell

        on cleanText(valueText)
            set AppleScript's text item delimiters to {tab, linefeed, return}
            set parts to text items of (valueText as text)
            set AppleScript's text item delimiters to " "
            return parts as text
        end cleanText
        """
    }

    private static func writeKey(for tab: BrowserAudioTab) -> String {
        "\(tab.browserName):\(tab.windowIndex):\(tab.tabIndex)"
    }

    private func tabs(for target: BrowserTarget, matching _: Set<pid_t>) async -> [BrowserAudioTab] {
        let script = BrowserAudioScripts.scanScript(for: target)
        guard let output = await run(script: script) else {
            partialScanFailed.withLock { $0 = true }
            return []
        }
        // Inclusion uses the per-tab JS audible flag only. The old PID fallback matched Safari's
        // per-browser PID, so every Safari tab (playing or silent) appeared whenever any tab
        // played, and removing the playing tab left the others wrongly listed.
        return tabs(from: output, browserName: target.browserName)
            .filter(\.isAudible)
    }

    private func run(script: String) async -> String? {
        do {
            return try await scriptRunner.runAsync(script: script, timeout: Self.scriptTimeout)
        } catch is CancellationError {
            logger.info("Browser audio AppleScript cancelled")
            return nil
        } catch {
            logger.warning("Browser audio AppleScript failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func tabs(from output: String?, browserName: String) -> [BrowserAudioTab] {
        output?
            .split(separator: "\n")
            .compactMap { BrowserAudioTab(line: String($0), browserName: browserName) } ?? []
    }
}

/// Outcome of one volume write: either it ran (success/failure) or a newer write superseded it.
enum VolumeWriteOutcome: Sendable {
    case written(Bool)
    case superseded
}

/// Tracks at most one in-flight volume write per browser target.
/// A new write for the same target cancels the previous one, so slider bursts cannot queue stale writes.
///
/// `Sendable` is *checked*: the only mutable state is the `inFlight` dictionary, which lives inside an
/// `OSAllocatedUnfairLock`. The lock is never held while a task is cancelled (the previous task is returned
/// from the critical section and cancelled afterwards), so no lock is held across a cancellation hop.
/// Concurrently covered by the 100+ parallel same/different target tests in `AppleScriptContractTests`.
final class InflightVolumeWrites: Sendable {
    private struct Entry: Sendable {
        let id: UUID
        let task: Task<VolumeWriteOutcome, Never>
    }

    private struct State: Sendable {
        var entries: [String: Entry] = [:]
        var totalBegins = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    /// Registers `task` as the current write for `key` and cancels whatever it replaced.
    func begin(key: String, id: UUID, task: Task<VolumeWriteOutcome, Never>) {
        let previous = state.withLock { state -> Task<VolumeWriteOutcome, Never>? in
            let previous = state.entries[key]?.task
            state.entries[key] = Entry(id: id, task: task)
            state.totalBegins += 1
            return previous
        }
        previous?.cancel()
    }

    /// Removes the entry only when it still belongs to `id`; a newer write may own the slot by now.
    func finish(key: String, id: UUID) {
        state.withLock { state in
            guard state.entries[key]?.id == id else { return }
            state.entries.removeValue(forKey: key)
        }
    }

    /// Number of writes ever registered; lets a test wait until a burst has fully registered a target.
    var totalBegins: Int {
        state.withLock { $0.totalBegins }
    }
}

extension BrowserAudioController: BrowserAudioControlling {}
