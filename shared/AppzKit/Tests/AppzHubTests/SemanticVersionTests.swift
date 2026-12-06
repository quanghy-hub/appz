import AppzHub
import Testing

@Suite("SemanticVersion")
struct SemanticVersionTests {
    @Test
    func parsesPlainAndPrefixedVersions() {
        #expect(SemanticVersion("1.2.3") == SemanticVersion(major: 1, minor: 2, patch: 3))
        #expect(SemanticVersion("v2.0.1") == SemanticVersion(major: 2, minor: 0, patch: 1))
        #expect(SemanticVersion("V2.0.1") == SemanticVersion(major: 2, minor: 0, patch: 1))
    }

    @Test
    func padsMissingComponents() {
        #expect(SemanticVersion("3") == SemanticVersion(major: 3, minor: 0, patch: 0))
        #expect(SemanticVersion("3.4") == SemanticVersion(major: 3, minor: 4, patch: 0))
    }

    @Test
    func ignoresBuildMetadata() {
        #expect(SemanticVersion("1.2.3+42") == SemanticVersion(major: 1, minor: 2, patch: 3))
    }

    @Test
    func ordersNumericallyNotLexically() throws {
        let older = try #require(SemanticVersion("1.9.0"))
        let newer = try #require(SemanticVersion("1.10.0"))
        #expect(older < newer)
    }

    @Test
    func prereleaseSortsBeforeRelease() throws {
        let beta = try #require(SemanticVersion("1.2.3-beta.2"))
        let release = try #require(SemanticVersion("1.2.3"))
        #expect(beta < release)
    }

    @Test
    func rejectsInvalidStrings() {
        #expect(SemanticVersion("") == nil)
        #expect(SemanticVersion("v") == nil)
        #expect(SemanticVersion("1.2.3.4") == nil)
        #expect(SemanticVersion("abc") == nil)
        #expect(SemanticVersion("1.x.3") == nil)
    }

    @Test
    func descriptionRoundTrips() {
        #expect(SemanticVersion("v1.2.3")?.description == "1.2.3")
        #expect(SemanticVersion("1.2.3-beta.1")?.description == "1.2.3-beta.1")
    }
}
