import AppzHub
import Foundation
import Testing

@Suite("UpdateChecker")
struct UpdateCheckerTests {
    private struct FakeFetcher: ReleaseFetching {
        let result: Result<[GitHubRelease], Error>

        func releases(owner _: String, repo _: String) async throws -> [GitHubRelease] {
            try result.get()
        }
    }

    private func release(_ tag: String, draft: Bool = false, prerelease: Bool = false) -> GitHubRelease {
        GitHubRelease(
            tagName: tag,
            htmlURL: "https://github.com/quanghy-hub/appz/releases/tag/\(tag)",
            draft: draft,
            prerelease: prerelease
        )
    }

    @Test
    func picksHighestVersionForTagPrefix() {
        let result = UpdateChecker.evaluate(
            [release("dictation-z-v0.2.0"), release("dictation-z-v0.10.0"), release("dictation-z-v0.9.0")],
            currentVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
            tagPrefix: "dictation-z-"
        )
        guard case let .updateAvailable(info) = result else {
            Issue.record("Expected updateAvailable, got \(result)")
            return
        }
        #expect(info.version == SemanticVersion(major: 0, minor: 10, patch: 0))
        #expect(info.tag == "dictation-z-v0.10.0")
    }

    @Test
    func ignoresOtherAppsDraftAndPrerelease() {
        let result = UpdateChecker.evaluate(
            [
                release("tapmouse-v9.0.0"),
                release("dictation-z-v2.0.0", draft: true),
                release("dictation-z-v2.1.0", prerelease: true),
                release("dictation-z-v1.1.0")
            ],
            currentVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            tagPrefix: "dictation-z-"
        )
        guard case let .updateAvailable(info) = result else {
            Issue.record("Expected updateAvailable, got \(result)")
            return
        }
        #expect(info.version == SemanticVersion(major: 1, minor: 1, patch: 0))
    }

    @Test
    func reportsUpToDateWhenCurrentIsLatest() {
        let result = UpdateChecker.evaluate(
            [release("app-v1.2.0")],
            currentVersion: SemanticVersion(major: 1, minor: 2, patch: 0),
            tagPrefix: "app-"
        )
        #expect(result == .upToDate(current: SemanticVersion(major: 1, minor: 2, patch: 0)))
    }

    @Test
    func reportsNoMatchingReleaseWhenPrefixMisses() {
        let result = UpdateChecker.evaluate(
            [release("other-v5.0.0")],
            currentVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            tagPrefix: "app-"
        )
        #expect(result == .noMatchingRelease)
    }

    @Test
    func withoutPrefixAcceptsAnyTag() {
        let result = UpdateChecker.evaluate(
            [release("v1.0.0"), release("v1.3.0")],
            currentVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            tagPrefix: nil
        )
        guard case let .updateAvailable(info) = result else {
            Issue.record("Expected updateAvailable, got \(result)")
            return
        }
        #expect(info.version == SemanticVersion(major: 1, minor: 3, patch: 0))
    }

    @Test
    func mapsOfflineErrorToFriendlyMessage() async {
        let checker = UpdateChecker(
            owner: "quanghy-hub",
            repo: "appz",
            currentVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            fetcher: FakeFetcher(result: .failure(URLError(.notConnectedToInternet)))
        )
        let result = await checker.check()
        #expect(result == .failed("Không có kết nối mạng."))
    }

    @Test
    func mapsRepositoryNotFoundToNeedsToken() async {
        let checker = UpdateChecker(
            owner: "quanghy-hub",
            repo: "appz",
            currentVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            fetcher: FakeFetcher(result: .failure(HubUpdateError.repositoryNotFound))
        )
        #expect(await checker.check() == .authenticationRequired)
    }

    @Test
    func decodesGitHubReleaseJSON() throws {
        let json = """
        [{
          "tag_name": "dictation-z-v0.3.0",
          "name": "Dictation-Z 0.3.0",
          "body": "Sửa lỗi dán.",
          "html_url": "https://github.com/quanghy-hub/appz/releases/tag/dictation-z-v0.3.0",
          "published_at": "2026-12-05T10:00:00Z",
          "draft": false,
          "prerelease": false
        }]
        """
        let releases = try JSONDecoder().decode([GitHubRelease].self, from: Data(json.utf8))
        #expect(releases.count == 1)
        #expect(releases[0].tagName == "dictation-z-v0.3.0")
        #expect(releases[0].body == "Sửa lỗi dán.")
        #expect(releases[0].draft == false)
    }
}
