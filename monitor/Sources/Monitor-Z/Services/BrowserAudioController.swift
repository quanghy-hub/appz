import AppKit
import Foundation
import os

/// Abstraction over BrowserAudioController so AudioSessionCatalog can be tested
/// without NSWorkspace or real AppleScript calls.
protocol BrowserAudioControlling: Sendable {
    func audibleTabs(matching audibleProcessIDs: Set<pid_t>) async -> [BrowserAudioTab]
    func setVolume(_ volume: Double, for tab: BrowserAudioTab) async -> Bool
}

final class BrowserAudioController: Sendable {
    /// Budget for a single script execution; matches the osascript fallback timeout.
    static let scriptTimeout: TimeInterval = 8.0

    private let scriptRunner: AppleScriptRunning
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
        let safariRunning = await isApplicationRunning("com.apple.Safari")
        let chromeRunning = await isApplicationRunning("com.google.Chrome")

        async let safari = safariRunning ? safariTabs(matching: audibleProcessIDs) : []
        async let chrome = chromeRunning ? chromeTabs(matching: audibleProcessIDs) : []
        return await safari + chrome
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
            _ = try await runner.runAsync(script: script, timeout: timeout)
            return .written(true)
        } catch is CancellationError {
            logger.info("Browser audio volume write superseded by a newer write")
            return .superseded
        } catch {
            logger.warning("Browser audio AppleScript failed: \(error.localizedDescription)")
            return .written(false)
        }
    }

    private static func volumeScript(volume: Double, for tab: BrowserAudioTab) -> String? {
        let javaScript = BrowserAudioScripts.setMediaVolumeJavaScript(volume: volume)
        switch tab.browserName {
        case "Safari":
            return """
            tell application "Safari"
                do JavaScript "\(javaScript)" in tab \(tab.tabIndex) of window \(tab.windowIndex)
            end tell
            """
        case "Google Chrome":
            return """
            tell application "Google Chrome"
                execute javascript "\(javaScript)" in tab \(tab.tabIndex) of window \(tab.windowIndex)
            end tell
            """
        default:
            return nil
        }
    }

    private static func writeKey(for tab: BrowserAudioTab) -> String {
        "\(tab.browserName):\(tab.windowIndex):\(tab.tabIndex)"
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

    /// Number of targets with a registered write (test/diagnostics helper).
    var targetCount: Int {
        state.withLock { $0.entries.count }
    }

    /// Number of writes ever registered; lets a test wait until a burst has fully registered a target.
    var totalBegins: Int {
        state.withLock { $0.totalBegins }
    }
}

extension BrowserAudioController: BrowserAudioControlling {}
