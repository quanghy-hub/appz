import Foundation
import Testing

/// Cancellation and streaming behaviour of the fd child process: these tests drive real
/// `/bin/sh` scripts so the terminate → SIGKILL path is exercised end to end.
@Suite("FdIndexer process lifecycle")
struct FdIndexerLifecycleTests {
    private func makeScript(_ body: String) throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FdLifecycle-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let script = dir.appendingPathComponent("fake-fd")
        try body.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return script
    }

    @Test func cancellationStopsTheChildAndKeepsPartialOutput() async throws {
        // Prints one record, then sleeps: only a real termination ends the scan.
        // (`exec` keeps the pid so SIGTERM reaches the sleeping process itself.)
        let script = try makeScript("""
        #!/bin/sh
        printf '/tmp/from-fake/\\0'
        exec sleep 30
        """)

        let start = Date()
        let task = Task {
            await FdIndexer.scanAsync(
                roots: [URL(fileURLWithPath: "/tmp", isDirectory: true)],
                executable: script,
                timeout: 60
            )
        }
        // Give the child time to print its record, then cancel.
        try await Task.sleep(for: .milliseconds(250)) // sub-allow fixed sleep: fake fd child needs time to print its record before cancellation
        task.cancel()
        let result = await task.value

        let elapsed = Date().timeIntervalSince(start)
        #expect(elapsed < 10, "cancellation must not wait for the 10s watchdog (took \(elapsed)s)")
        #expect(result?.failure == .cancelled)
        #expect(result?.entries.contains { $0.name == "from-fake" } == true)
    }

    @Test func timeoutReturnsPartialResultsInsteadOfFallingBack() async throws {
        let script = try makeScript("""
        #!/bin/sh
        printf '/tmp/slow/\\0'
        exec sleep 30
        """)
        let start = Date()
        let result = await FdIndexer.scanAsync(
            roots: [URL(fileURLWithPath: "/tmp", isDirectory: true)],
            executable: script,
            timeout: 0.4
        )
        let elapsed = Date().timeIntervalSince(start)

        #expect(elapsed < 10, "the watchdog must fire at the configured timeout (took \(elapsed)s)")
        #expect(result?.failure == .timedOut)
        #expect(result?.entries.contains { $0.name == "slow" } == true)
    }

    @Test func stdoutIsCappedAndStreamedInsteadOfBuffered() async throws {
        // Emits far more records than the cap; the runner must stop early.
        let script = try makeScript("""
        #!/bin/sh
        i=0
        while [ $i -lt 50000 ]; do
          printf '/tmp/bulk/%s/\\0' "$i"
          i=$((i + 1))
        done
        """)
        let start = Date()
        let result = await FdIndexer.scanAsync(
            roots: [URL(fileURLWithPath: "/tmp", isDirectory: true)],
            maxEntries: 500,
            executable: script,
            timeout: 60
        )
        let elapsed = Date().timeIntervalSince(start)

        #expect(result?.truncated == true)
        #expect((result?.entries.count ?? 0) <= 501, "cap must bound the result set")
        #expect(elapsed < 20)
    }

    @Test func stderrIsCapturedForDiagnostics() async throws {
        let script = try makeScript("""
        #!/bin/sh
        echo "fake fd exploded" >&2
        exit 3
        """)
        let result = await FdIndexer.scanAsync(
            roots: [URL(fileURLWithPath: "/tmp", isDirectory: true)],
            executable: script
        )
        #expect(result?.failure == .failed(status: 3))
        #expect(result?.diagnostics?.contains("fake fd exploded") == true)
    }

    @Test func emptyOutputKeepsTheRootsOnly() async throws {
        let script = try makeScript("""
        #!/bin/sh
        exit 0
        """)
        let result = await FdIndexer.scanAsync(
            roots: [URL(fileURLWithPath: "/tmp", isDirectory: true)],
            executable: script
        )
        #expect(result?.failure == nil)
        #expect(result?.entries.map(\.name) == ["tmp"])
    }

    @Test func alreadyCancelledScanNeverWaitsForTheChild() async throws {
        let script = try makeScript("""
        #!/bin/sh
        exec sleep 30
        """)
        let task = Task { () -> FolderScanResult? in
            withUnsafeCurrentTask { $0?.cancel() }
            return await FdIndexer.scanAsync(
                roots: [URL(fileURLWithPath: "/tmp", isDirectory: true)],
                executable: script,
                timeout: 60
            )
        }
        let start = Date()
        let result = await task.value
        #expect(Date().timeIntervalSince(start) < 5, "a cancelled task must not run fd to completion")
        #expect(result?.failure == .cancelled)
    }

    @Test func missingExecutableMeansUnavailable() async {
        // nil (not a failure) is what lets the caller use the DFS fallback.
        let result = await FdIndexer.scanAsync(roots: [URL(fileURLWithPath: "/tmp")], executable: nil)
        #expect(result == nil)
    }

    @Test func folderIndexerHonoursCancellation() {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
        let result = FolderIndexer.scan(roots: [root], isCancelled: { true })
        #expect(result.failure == .cancelled)
        #expect(result.entries.isEmpty)
        #expect(result.truncated)
    }
}
