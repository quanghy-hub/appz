import Foundation
import os
import Testing

// MARK: - Contract tests for the osascript boundary

/// Locks down the *contract* of the script boundary rather than implementation details:
/// how the script string crosses the process boundary (argument escaping), how exit status / stderr /
/// timeout / cancellation are mapped to errors, and how concurrent volume writes are ordered per target.
///
/// Every test uses gates, `TestHelpers.eventually` and TaskGroups — never a fixed sleep.
@Suite("AppleScript boundary contract")
struct AppleScriptBoundaryContractTests {
    private static func shellRunner(timeout: TimeInterval = 5) -> OsaScriptRunner {
        OsaScriptRunner(
            executableURL: URL(fileURLWithPath: "/bin/sh"),
            extraArguments: ["-c"],
            timeoutSeconds: timeout
        )
    }

    private func tab(window: Int, tab: Int, browser: String = "Safari") throws -> BrowserAudioTab {
        try #require(BrowserAudioTab(
            line: "\(window)\t\(tab)\t100\tTab\t1\t1\thttps://example.com",
            browserName: browser
        ))
    }

    // MARK: - Argument escaping

    @Test("The script crosses the process boundary as one unchanged argument")
    func scriptArgumentIsVerbatim() throws {
        // /bin/echo receives exactly one argument: any shell interpretation, argument splitting or quote
        // mangling would change the bytes. The script carries quotes, an escaped quote, `$`, backticks,
        // a glob, a shell separator and a newline.
        let runner = OsaScriptRunner(
            executableURL: URL(fileURLWithPath: "/bin/echo"),
            extraArguments: [],
            timeoutSeconds: 5
        )
        let script = #"tell application "Safari" to do JavaScript "alert('$HOME `id` * \"x\"')""#
            + "\nsecond line ; echo not-executed"
        let output = try runner.run(script: script)
        #expect(output == script + "\n", "The script must arrive verbatim, with no shell or quote mangling")
    }

    @Test("Quotes and shell separators in the script body are not interpreted by the boundary")
    func shellSeparatorsNotInterpreted() throws {
        // `-c` hands the script to the shell, but the *runner* must not pre-escape or split it: the script's
        // own quoting survives and the `;` separator only splits it where the script itself says so.
        let output = try Self.shellRunner().run(script: #"printf '%s|' "a b" "c;d""#)
        #expect(output == "a b|c;d|")
    }

    @Test("Default script timeout is the documented 8 seconds")
    func defaultTimeoutIsEightSeconds() {
        #expect(OsaScriptRunner().timeoutSeconds == 8)
        #expect(BrowserAudioController.scriptTimeout == 8)
    }

    // MARK: - Exit status and stderr

    @Test("Non-zero exit surfaces the status code and the stderr text")
    func nonZeroExitCarriesStatusAndStderr() {
        do {
            _ = try Self.shellRunner().run(script: "echo 'boom: tab 3 not found' >&2; exit 7")
            Issue.record("A non-zero exit must throw")
        } catch {
            let error = error as NSError
            #expect(error.domain == "OsaScriptRunner")
            #expect(error.code == 7)
            #expect(error.localizedDescription.contains("boom: tab 3 not found"))
        }
    }

    @Test("Stderr is kept out of stdout on success")
    func stderrDoesNotLeakIntoStdout() throws {
        let output = try Self.shellRunner().run(script: "echo 'warning on stderr' >&2; printf 'true'")
        #expect(output == "true", "A successful run must return stdout only")
        #expect(!output.contains("warning"))
    }

    @Test("Multi-line stdout survives the pipe readers intact")
    func multiLineStdoutIntact() throws {
        let output = try Self.shellRunner().run(script: "printf '1\\t2\\t3\\n4\\t5\\t6\\n'")
        #expect(output == "1\t2\t3\n4\t5\t6\n")
    }

    // MARK: - Timeout

    @Test("runAsync enforces its timeout instead of hanging on a stuck script", .timeLimit(.minutes(1)))
    func asyncTimeoutFires() async {
        let executor = AppleScriptSerialExecutor()
        let runner = OsaScriptRunner(
            executableURL: URL(fileURLWithPath: "/bin/sleep"),
            extraArguments: [],
            timeoutSeconds: 30
        )
        do {
            _ = try await executor.executeAsync(timeout: 0.2) { try runner.run(script: "30") }
            Issue.record("A hung script must time out")
        } catch {
            let error = error as NSError
            #expect(error.domain == "AppleScriptSerialExecutor")
            #expect(error.code == -1)
            #expect(error.localizedDescription.contains("timed out"))
        }
    }

    // MARK: - Cancellation

    @Test(
        "Cancelling a queued run resolves with CancellationError and never reaches the process",
        .timeLimit(.minutes(1))
    )
    func cancellationNeverReachesProcess() async throws {
        let executor = AppleScriptSerialExecutor()
        let runner = Self.shellRunner()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("applescript-contract-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let marker = directory.appendingPathComponent("ran")

        // Hold the serial queue at a gate (no sleep) so the cancelled call is definitely still queued.
        let entered = OneShotLatch()
        let release = OneShotLatch()
        let blocker = Task {
            try? await executor.executeAsync(timeout: 30) { () -> Int in
                entered.open()
                release.waitUntilOpen()
                return 0
            }
        }
        #expect(await TestHelpers.eventually { entered.isOpen }, "The blocker must occupy the serial queue")

        let cancelled = Task { () -> Bool in
            do {
                _ = try await executor.executeAsync(timeout: 30) {
                    try runner.run(script: "printf ran > '\(marker.path)'")
                }
                return true
            } catch is CancellationError {
                return false
            } catch {
                return false
            }
        }
        cancelled.cancel()
        release.open()
        _ = await blocker.value
        let ran = await cancelled.value
        #expect(ran == false, "A cancelled call must resolve with CancellationError")
        #expect(!FileManager.default.fileExists(atPath: marker.path), "A cancelled queued script must not run")
    }

    // MARK: - Concurrency: the serial executor

    @Test("150 parallel calls each get their own result and never overlap", .timeLimit(.minutes(2)))
    func parallelCallsSerialiseAndKeepResults() async {
        let executor = AppleScriptSerialExecutor()
        let activity = ConcurrencyProbe()

        let results = await withTaskGroup(of: (Int, String?).self) { group in
            for index in 0 ..< 150 {
                group.addTask {
                    let value = try? await executor.executeAsync(timeout: 30) { () -> String in
                        activity.enter()
                        // Bounded busy work so an overlap would be observed without sleeping.
                        var spins = 0
                        for _ in 0 ..< 500 {
                            spins &+= 1
                        }
                        activity.leave()
                        return "result-\(index)-\(spins > 0 ? 1 : 0)"
                    }
                    return (index, value)
                }
            }
            var collected: [(Int, String?)] = []
            for await pair in group {
                collected.append(pair)
            }
            return collected
        }

        #expect(results.count == 150)
        #expect(activity.maxConcurrent == 1, "At most one script may be live at a time")
        for (index, value) in results {
            #expect(value == "result-\(index)-1", "Caller \(index) must receive its own result")
        }
    }

    @Test("Mixed cancellation and completion stress resolves every call exactly once", .timeLimit(.minutes(2)))
    func mixedCancellationStress() async {
        let executor = AppleScriptSerialExecutor()
        let outcomes = await withTaskGroup(of: Bool.self) { group in
            for index in 0 ..< 150 {
                let task = Task { () -> Bool in
                    do {
                        _ = try await executor.executeAsync(timeout: 30) { index * 2 }
                        return true
                    } catch is CancellationError {
                        return false
                    } catch {
                        return false
                    }
                }
                if index % 3 == 0 {
                    task.cancel()
                }
                group.addTask { await task.value }
            }
            var count = 0
            for await _ in group {
                count += 1
            }
            return count
        }
        // A double resume would have crashed the process; every call must also terminate.
        #expect(outcomes == 150)
    }

    // MARK: - Concurrency: the process runner (pipe buffers + group accounting)

    @Test("100 parallel process runs each keep their own stdout and stderr", .timeLimit(.minutes(2)))
    func parallelProcessRunsKeepOutput() async {
        let runner = Self.shellRunner(timeout: 30)
        let results = await withTaskGroup(of: (Int, String).self) { group in
            for index in 0 ..< 100 {
                group.addTask {
                    do {
                        let output = try runner.run(script: "echo out-\(index)")
                        return (index, "stdout:" + output.trimmingCharacters(in: .whitespacesAndNewlines))
                    } catch {
                        let message = (error as NSError).localizedDescription
                        return (index, "stderr:" + message.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
            }
            var collected: [(Int, String)] = []
            for await pair in group {
                collected.append(pair)
            }
            return collected
        }

        #expect(results.count == 100)
        for (index, value) in results {
            #expect(value == "stdout:out-\(index)", "Run \(index) leaked another call's pipe output")
        }
    }

    @Test("100 parallel failing runs each report their own stderr", .timeLimit(.minutes(2)))
    func parallelProcessRunsKeepStderr() async {
        let runner = Self.shellRunner(timeout: 30)
        let results = await withTaskGroup(of: (Int, String).self) { group in
            for index in 0 ..< 100 {
                group.addTask {
                    do {
                        _ = try runner.run(script: "echo err-\(index) >&2; exit 3")
                        return (index, "no-error")
                    } catch {
                        return (index, (error as NSError).localizedDescription)
                    }
                }
            }
            var collected: [(Int, String)] = []
            for await pair in group {
                collected.append(pair)
            }
            return collected
        }

        #expect(results.count == 100)
        for (index, value) in results {
            #expect(value == "err-\(index)", "Run \(index) reported the wrong stderr payload")
        }
    }

    // MARK: - Concurrent volume writes

    @Test("A 100-write burst to one target keeps only the newest write registered")
    func burstToOneTargetKeepsNewest() {
        let writes = InflightVolumeWrites()
        var tasks: [Task<VolumeWriteOutcome, Never>] = []
        var ids: [UUID] = []
        for _ in 0 ..< 100 {
            let id = UUID()
            let task = Task<VolumeWriteOutcome, Never> { .written(true) }
            ids.append(id)
            tasks.append(task)
            writes.begin(key: "Safari:1:1", id: id, task: task)
        }

        for (index, task) in tasks.enumerated() where index < tasks.count - 1 {
            #expect(task.isCancelled, "Write \(index) must be superseded by the write that replaced it")
        }
        #expect(!tasks[99].isCancelled, "Only the newest write may stay in flight")
        #expect(writes.totalBegins == 100)

        // A stale write finishing later must not free the slot owned by the newest write:
        // a subsequent write still supersedes (cancels) the newest task, proving the slot survived.
        writes.finish(key: "Safari:1:1", id: ids[50])
        let extraID = UUID()
        let extraTask = Task<VolumeWriteOutcome, Never> { .written(true) }
        writes.begin(key: "Safari:1:1", id: extraID, task: extraTask)
        #expect(tasks[99].isCancelled, "A stale finish must not drop the newest write's slot")

        writes.finish(key: "Safari:1:1", id: extraID)
    }

    @Test("Writes to different targets never cancel each other")
    func differentTargetsDoNotCancel() {
        let writes = InflightVolumeWrites()
        var tasks: [Task<VolumeWriteOutcome, Never>] = []
        for index in 0 ..< 100 {
            let task = Task<VolumeWriteOutcome, Never> { .written(true) }
            tasks.append(task)
            writes.begin(key: "Safari:\(index):1", id: UUID(), task: task)
        }
        #expect(tasks.allSatisfy { !$0.isCancelled }, "A write for another target must not be cancelled")
        #expect(writes.totalBegins == 100)
    }

    @Test("200 parallel begin/finish calls on one target stay consistent", .timeLimit(.minutes(1)))
    func parallelBeginFinishStress() async {
        let writes = InflightVolumeWrites()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 200 {
                group.addTask {
                    let id = UUID()
                    let task = Task<VolumeWriteOutcome, Never> { .written(true) }
                    writes.begin(key: "Safari:1:1", id: id, task: task)
                    writes.finish(key: "Safari:1:1", id: id)
                }
            }
        }
        // Every write finished; all 200 registrations reached the boundary.
        #expect(writes.totalBegins == 200)
    }

    @Test("100 concurrent writes across 100 targets all reach the boundary, one at a time", .timeLimit(.minutes(2)))
    func concurrentWritesToDistinctTargetsSerialise() async throws {
        let runner = RecordingScriptRunner(holdFirstScript: false)
        let controller = BrowserAudioController(scriptRunner: runner, isApplicationRunning: { _ in false })
        let targets = try (0 ..< 100).map { try tab(window: $0 % 7 + 1, tab: $0 + 1) }

        await withTaskGroup(of: Bool.self) { group in
            for target in targets {
                group.addTask { await controller.setVolume(0.5, for: target) }
            }
            for await succeeded in group {
                #expect(succeeded)
            }
        }

        #expect(runner.executedScripts.count == 100, "Distinct targets must not cancel each other")
        #expect(runner.maxConcurrent == 1, "The script boundary must never run two scripts at once")
    }

    @Test("The newest write is the last script to reach the boundary", .timeLimit(.minutes(1)))
    func newestWriteLandsLast() async throws {
        let runner = RecordingScriptRunner(holdFirstScript: true)
        let controller = BrowserAudioController(scriptRunner: runner, isApplicationRunning: { _ in false })
        let target = try tab(window: 1, tab: 1)

        let held = Task { await controller.setVolume(0.1, for: target) }
        #expect(
            await TestHelpers.eventually { runner.hasScriptInFlight },
            "The first write must reach the script boundary"
        )

        let newer = Task { await controller.setVolume(0.9, for: target) }
        runner.releaseHeldScript()

        #expect(await held.value)
        #expect(await newer.value)

        let executed = runner.executedScripts
        #expect(executed.count == 2, "Both writes land, the superseded one is not a failure")
        #expect(executed.first?.contains("0.100") == true)
        #expect(executed.last?.contains("0.900") == true, "Writes must never land out of order")
    }

    @Test(
        "A 21-write burst to one target collapses to the in-flight write plus the newest one",
        .timeLimit(.minutes(1))
    )
    func burstToSameTargetCollapses() async throws {
        let writes = InflightVolumeWrites()
        let runner = RecordingScriptRunner(holdFirstScript: true)
        let controller = BrowserAudioController(
            scriptRunner: runner,
            volumeWrites: writes,
            isApplicationRunning: { _ in false }
        )
        let target = try tab(window: 1, tab: 1)

        // The first write reaches the boundary and is held there.
        let held = Task { await controller.setVolume(0.1, for: target) }
        #expect(
            await TestHelpers.eventually { runner.hasScriptInFlight },
            "The first write must reach the script boundary"
        )

        // Every newer write for the same target supersedes the previous one (slider ticks).
        var burst: [Task<Bool, Never>] = []
        for step in 1 ... 20 {
            let value = Double(step) / 20
            burst.append(Task { await controller.setVolume(value, for: target) })
        }
        // Deterministic gate: release only once the whole burst is registered for this target.
        #expect(
            await TestHelpers.eventually { writes.totalBegins == 21 },
            "All 21 writes must register before the boundary is released"
        )
        runner.releaseHeldScript()

        #expect(await held.value, "The superseded in-flight write is not a failure")
        for write in burst {
            #expect(await write.value, "A superseded write is not reported as a failure")
        }

        let executed = runner.executedScripts
        #expect(executed.count == 2, "Only the in-flight write and the newest one may run, got \(executed.count)")
        #expect(executed.first?.contains("0.100") == true, "The write that was already running still lands")
        let burstValues = Set((1 ... 20).map { String(format: "%.3f", Double($0) / 20) })
        let survivor = try #require(executed.last)
        #expect(
            burstValues.contains(where: survivor.contains),
            "The surviving write must be one of the burst values, got: \(survivor)"
        )

        // A write issued after the burst lands deterministically last: no out-of-order writes.
        let final = await controller.setVolume(0.75, for: target)
        #expect(final)
        #expect(runner.executedScripts.last?.contains("0.750") == true)
    }
}

// MARK: - Test doubles

/// One-shot latch: `open()` releases every waiter. Lets tests hold the serial queue without sleeping.
final class OneShotLatch: Sendable {
    private let opened = OSAllocatedUnfairLock(initialState: false)
    private let semaphore = DispatchSemaphore(value: 0)

    var isOpen: Bool {
        opened.withLock { $0 }
    }

    func open() {
        let wasOpen = opened.withLock { state -> Bool in
            defer { state = true }
            return state
        }
        if !wasOpen {
            semaphore.signal()
        }
    }

    func waitUntilOpen() {
        guard !isOpen else { return }
        semaphore.wait()
        // Pass the wake-up on so concurrent waiters also proceed.
        semaphore.signal()
    }
}

/// Tracks how many scripts are running at the same time, without sleeping.
final class ConcurrencyProbe: Sendable {
    private struct State: Sendable {
        var active = 0
        var maxConcurrent = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    var maxConcurrent: Int {
        state.withLock { $0.maxConcurrent }
    }

    func enter() {
        state.withLock { state in
            state.active += 1
            state.maxConcurrent = max(state.maxConcurrent, state.active)
        }
    }

    func leave() {
        state.withLock { $0.active -= 1 }
    }
}

/// AppleScript runner double that records the scripts that really reach the boundary and can hold the
/// first one at a gate, so a test can prove write ordering without sleeping.
final class RecordingScriptRunner: AppleScriptRunning, Sendable {
    private struct State: Sendable {
        var executedScripts: [String] = []
        var active = 0
        var maxConcurrent = 0
    }

    private let executor = AppleScriptSerialExecutor()
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let entered = OneShotLatch()
    private let hold: Bool
    private let release = OneShotLatch()

    init(holdFirstScript: Bool) {
        hold = holdFirstScript
    }

    var executedScripts: [String] {
        state.withLock { $0.executedScripts }
    }

    var maxConcurrent: Int {
        state.withLock { $0.maxConcurrent }
    }

    /// True once a script is inside `run` and blocked at the gate.
    var hasScriptInFlight: Bool {
        entered.isOpen
    }

    func releaseHeldScript() {
        release.open()
    }

    func run(script: String) throws -> String {
        try perform(script)
    }

    func runAsync(script: String, timeout: TimeInterval?) async throws -> String {
        try await executor.executeAsync(timeout: timeout) {
            try self.perform(script)
        }
    }

    private func perform(_ script: String) throws -> String {
        state.withLock { state in
            state.active += 1
            state.maxConcurrent = max(state.maxConcurrent, state.active)
        }
        defer { state.withLock { $0.active -= 1 } }

        if hold, !release.isOpen {
            entered.open()
            release.waitUntilOpen()
        }

        state.withLock { $0.executedScripts.append(script) }
        return "true"
    }
}
