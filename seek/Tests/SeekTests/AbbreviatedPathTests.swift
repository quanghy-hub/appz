import Testing

@Suite("abbreviatedParentPath")
struct AbbreviatedPathTests {
    private let home = "/Users/testuser"

    // MARK: - Exact home match

    @Test func pathEqualToHomeReturnsOnlyTilde() {
        #expect(abbreviatedParentPath(of: home, home: home) == "~")
    }

    // MARK: - Paths under home

    @Test func directChildOfHomeIsAbbreviated() {
        let path = home + "/Applications"
        #expect(abbreviatedParentPath(of: path, home: home) == "~/Applications")
    }

    @Test func nestedPathUnderHomeIsAbbreviated() {
        let path = home + "/Library/Application Support"
        #expect(abbreviatedParentPath(of: path, home: home) == "~/Library/Application Support")
    }

    @Test func deeplyNestedPathIsAbbreviated() {
        let path = home + "/a/b/c/d"
        #expect(abbreviatedParentPath(of: path, home: home) == "~/a/b/c/d")
    }

    // MARK: - Paths outside home

    @Test func applicationsDirectoryNotAbbreviated() {
        let path = "/Applications"
        #expect(abbreviatedParentPath(of: path, home: home) == "/Applications")
    }

    @Test func systemLibraryNotAbbreviated() {
        let path = "/System/Library/CoreServices"
        #expect(abbreviatedParentPath(of: path, home: home) == "/System/Library/CoreServices")
    }

    @Test func rootPathNotAbbreviated() {
        #expect(abbreviatedParentPath(of: "/", home: home) == "/")
    }

    // MARK: - Edge: path that starts with home but isn't under it (no slash)

    @Test func pathWithHomePrefixButNoSlashIsNotAbbreviated() {
        // e.g. home = /Users/test  path = /Users/testuser2  — must NOT abbreviate
        let narrowHome = "/Users/test"
        let path = "/Users/testuser2/Apps"
        #expect(abbreviatedParentPath(of: path, home: narrowHome) == "/Users/testuser2/Apps")
    }

    // MARK: - Trailing slash behaviour (preserves as-is after home prefix check)

    @Test func pathWithTrailingSlashOutsideHomePassesThrough() {
        let path = "/Applications/"
        #expect(abbreviatedParentPath(of: path, home: home) == "/Applications/")
    }

    @Test func pathWithTrailingSlashUnderHomeIsAbbreviated() {
        let path = home + "/Applications/"
        #expect(abbreviatedParentPath(of: path, home: home) == "~/Applications/")
    }

    // MARK: - Different home values

    @Test func differentHomeAbbreviatesCorrectly() {
        let altHome = "/home/deploy"
        let path = altHome + "/projects"
        #expect(abbreviatedParentPath(of: path, home: altHome) == "~/projects")
    }
}
