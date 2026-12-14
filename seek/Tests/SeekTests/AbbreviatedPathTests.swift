import Testing

@Suite("AbbreviatedPath")
struct AbbreviatedPathTests {
    private let home = "/Users/testuser"

    // MARK: - Exact home match

    @Test func pathEqualToHomeReturnsOnlyTilde() {
        #expect(AbbreviatedPath.abbreviatedPath(home, home: home) == "~")
    }

    // MARK: - Paths under home

    @Test func directChildOfHomeIsAbbreviated() {
        let path = home + "/Applications"
        #expect(AbbreviatedPath.abbreviatedPath(path, home: home) == "~/Applications")
    }

    @Test func nestedPathUnderHomeIsAbbreviated() {
        let path = home + "/Library/Application Support"
        #expect(AbbreviatedPath.abbreviatedPath(path, home: home) == "~/Library/Application Support")
    }

    @Test func deeplyNestedPathIsAbbreviated() {
        let path = home + "/a/b/c/d"
        #expect(AbbreviatedPath.abbreviatedPath(path, home: home) == "~/a/b/c/d")
    }

    // MARK: - Paths outside home

    @Test func applicationsDirectoryNotAbbreviated() {
        let path = "/Applications"
        #expect(AbbreviatedPath.abbreviatedPath(path, home: home) == "/Applications")
    }

    @Test func systemLibraryNotAbbreviated() {
        let path = "/System/Library/CoreServices"
        #expect(AbbreviatedPath.abbreviatedPath(path, home: home) == "/System/Library/CoreServices")
    }

    @Test func rootPathNotAbbreviated() {
        #expect(AbbreviatedPath.abbreviatedPath("/", home: home) == "/")
    }

    // MARK: - Edge: path that starts with home but isn't under it (no slash)

    @Test func pathWithHomePrefixButNoSlashIsNotAbbreviated() {
        // e.g. home = /Users/test  path = /Users/testuser2  — must NOT abbreviate
        let narrowHome = "/Users/test"
        let path = "/Users/testuser2/Apps"
        #expect(AbbreviatedPath.abbreviatedPath(path, home: narrowHome) == "/Users/testuser2/Apps")
    }

    // MARK: - Trailing slash behaviour (preserves as-is after home prefix check)

    @Test func pathWithTrailingSlashOutsideHomePassesThrough() {
        let path = "/Applications/"
        #expect(AbbreviatedPath.abbreviatedPath(path, home: home) == "/Applications/")
    }

    @Test func pathWithTrailingSlashUnderHomeIsAbbreviated() {
        let path = home + "/Applications/"
        #expect(AbbreviatedPath.abbreviatedPath(path, home: home) == "~/Applications/")
    }

    // MARK: - Different home values

    @Test func differentHomeAbbreviatesCorrectly() {
        let altHome = "/home/deploy"
        let path = altHome + "/projects"
        #expect(AbbreviatedPath.abbreviatedPath(path, home: altHome) == "~/projects")
    }
}
