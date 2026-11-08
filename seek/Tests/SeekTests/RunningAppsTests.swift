import Foundation
import Testing

@MainActor
@Suite("RunningApps")
struct RunningAppsTests {
    private func info(_ name: String, bundleID: String?, regular: Bool = true, hasURL: Bool = true) -> RunningApps.Info {
        RunningApps.Info(
            bundleID: bundleID,
            name: name,
            url: hasURL ? URL(fileURLWithPath: "/Applications/\(name).app") : nil,
            isRegular: regular
        )
    }

    @Test func keepsOnlyRegularAppsWithURL() {
        let result = RunningApps.entries(
            from: [
                info("Safari", bundleID: "com.apple.Safari"),
                info("Helper", bundleID: "x.helper", regular: false),
                info("NoURL", bundleID: "x.nourl", hasURL: false)
            ],
            excluding: "com.best.seek",
            limit: 8
        )
        #expect(result.map(\.name) == ["Safari"])
    }

    @Test func excludesOwnBundle() {
        let result = RunningApps.entries(
            from: [info("Seek", bundleID: "com.best.seek"), info("Finder", bundleID: "com.apple.finder")],
            excluding: "com.best.seek",
            limit: 8
        )
        #expect(result.map(\.name) == ["Finder"])
    }

    @Test func sortsByNameAndRespectsLimit() {
        let result = RunningApps.entries(
            from: [info("Notes", bundleID: "a"), info("Calendar", bundleID: "b"), info("Safari", bundleID: "c")],
            excluding: nil,
            limit: 2
        )
        #expect(result.map(\.name) == ["Calendar", "Notes"])
    }

    @Test func excludesNilExclusionExcludesNothing() {
        let result = RunningApps.entries(
            from: [info("Seek", bundleID: "com.best.seek"), info("Finder", bundleID: "com.apple.finder")],
            excluding: nil,
            limit: 8
        )
        #expect(result.map(\.name) == ["Finder", "Seek"])
    }

    @Test func noURLIsFiltered() {
        let result = RunningApps.entries(
            from: [info("Ghost", bundleID: "x.ghost", hasURL: false), info("Real", bundleID: "x.real")],
            excluding: nil,
            limit: 8
        )
        #expect(result.map(\.name) == ["Real"])
    }

    @Test func accessoryPolicyIsFiltered() {
        let result = RunningApps.entries(
            from: [info("Accessory", bundleID: "x.acc", regular: false), info("Normal", bundleID: "x.normal")],
            excluding: nil,
            limit: 8
        )
        #expect(result.map(\.name) == ["Normal"])
    }

    @Test func emptyListReturnsEmpty() {
        let result = RunningApps.entries(from: [], excluding: "com.best.seek", limit: 8)
        #expect(result.isEmpty)
    }

    @Test func currentWithEmptyProviderReturnsEmpty() {
        let result = RunningApps.current(
            excluding: nil,
            limit: 8,
            applicationProvider: { [] }
        )
        #expect(result.isEmpty)
    }
}
