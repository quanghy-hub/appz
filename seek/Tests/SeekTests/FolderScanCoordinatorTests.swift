import Foundation
import Testing

/// The folder scan seam: single-flight, cooldown and the usage prune that must not run on an
/// incomplete (truncated) scan.
@MainActor
@Suite("FolderScanCoordinator")
struct FolderScanCoordinatorTests {
    private let stale = FolderEntry(name: "keep", url: URL(fileURLWithPath: "/Users/testuser/keep"))

    private func makeCoordinator(
        usage: UsageStore,
        truncated: Bool,
        failure: FolderScanFailure? = nil
    ) -> FolderScanCoordinator {
        FolderScanCoordinator(
            scanner: { _ in
                FolderScanResult(
                    entries: [FolderEntry(name: "repo", url: URL(fileURLWithPath: "/tmp/repo"))],
                    truncated: truncated,
                    unreadableRoots: [],
                    failure: failure
                )
            },
            rootsProvider: { [] },
            usage: usage,
            debounce: .milliseconds(20)
        )
    }

    private func seedUsage(_ usage: UsageStore) {
        usage.recordLaunch(AppEntry(name: stale.name, fileName: stale.name, url: stale.url, bundleID: nil))
    }

    private func finish(_ coordinator: FolderScanCoordinator) async -> Bool {
        await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { coordinator.lastScanDate != nil }
        }
    }

    @Test func truncatedScanKeepsFolderUsage() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let usage = UsageStore(defaults: defaults, key: "seek.folderUsage")
        seedUsage(usage)
        let coordinator = makeCoordinator(usage: usage, truncated: true)

        #expect(coordinator.refresh(force: true))
        let finished = await finish(coordinator)
        #expect(finished)
        #expect(usage.counts[stale.id] == 1, "a truncated scan is no proof the entry is gone")
    }

    @Test func completeScanPrunesMissingFolders() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let usage = UsageStore(defaults: defaults, key: "seek.folderUsage")
        seedUsage(usage)
        let coordinator = makeCoordinator(usage: usage, truncated: false)

        #expect(coordinator.refresh(force: true))
        let finished = await finish(coordinator)
        #expect(finished)
        #expect(usage.counts[stale.id] == nil)
    }

    @Test func failedScanKeepsFolderUsage() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let usage = UsageStore(defaults: defaults, key: "seek.folderUsage")
        seedUsage(usage)
        let coordinator = makeCoordinator(usage: usage, truncated: false, failure: .timedOut)

        #expect(coordinator.refresh(force: true))
        let finished = await finish(coordinator)
        #expect(finished)
        #expect(coordinator.status == FolderScanFailure.timedOut.userMessage)
        #expect(usage.counts[stale.id] == 1, "a timed-out scan must not prune history")
    }
}
