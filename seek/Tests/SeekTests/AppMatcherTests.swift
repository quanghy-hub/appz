import Foundation
import Testing

@Suite("AppMatcher Tests")
struct AppMatcherTests {
    private let entries: [AppEntry] = [
        AppEntry(name: "Safari", fileName: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app"), bundleID: nil),
        AppEntry(
            name: "System Settings", fileName: "System Settings",
            url: URL(fileURLWithPath: "/System/Applications/System Settings.app"), bundleID: "com.apple.systempreferences"
        ),
        AppEntry(
            name: "Visual Studio Code", fileName: "Visual Studio Code",
            url: URL(fileURLWithPath: "/Applications/Visual Studio Code.app"), bundleID: "com.microsoft.VSCode"
        ),
        AppEntry(name: "Calculator", fileName: "Calculator", url: URL(fileURLWithPath: "/System/Applications/Calculator.app"), bundleID: nil),
        AppEntry(name: "Notes", fileName: "Notes", url: URL(fileURLWithPath: "/System/Applications/Notes.app"), bundleID: "notes-id"),
        AppEntry(name: "Notion", fileName: "Notion", url: URL(fileURLWithPath: "/Applications/Notion.app"), bundleID: "notion-id"),
        AppEntry(name: "Cài đặt hệ thống", fileName: "System Settings App", url: URL(fileURLWithPath: "/Applications/Cai dat.app"), bundleID: "x.vi")
    ]

    private func names(_ query: String, limit: Int = 8) -> [String] {
        AppMatcher.rank(query: query, entries: entries, usage: [:], limit: limit).map(\.name)
    }

    @Test
    func prefixMatchRanksFirst() {
        #expect(names("saf").first == "Safari")
    }

    @Test
    func initialsMatchSystemSettings() {
        #expect(names("ss").first == "System Settings")
    }

    @Test
    func initialsMatchVisualStudioCode() {
        #expect(names("vsc").first == "Visual Studio Code")
    }

    @Test
    func diacriticInsensitiveVietnameseMatch() {
        let result = AppMatcher.rank(query: "cai dat", entries: entries, usage: [:])
        #expect(result.first?.bundleID == "x.vi")
    }

    @Test
    func emptyQueryReturnsNothing() {
        #expect(names("").isEmpty)
        #expect(names("   ").isEmpty)
    }

    @Test
    func unmatchedQueryReturnsNothing() {
        #expect(names("zzzq").isEmpty)
    }

    @Test
    func limitCapsResults() {
        #expect(names("s", limit: 2).count <= 2)
    }

    @Test
    func usageBonusPromotesFrequentApp() throws {
        let result = AppMatcher.rank(query: "no", entries: entries, usage: ["notion-id": 10])
        let notionIndex = try #require(result.firstIndex { $0.name == "Notion" })
        let notesIndex = try #require(result.firstIndex { $0.name == "Notes" })
        #expect(notionIndex < notesIndex)
    }
}

@Suite("AppMatcher Constants")
struct AppMatcherConstantsTests {
    @Test func usageCapAndWeightAreStable() {
        // Characterization: changing these constants would shift rankings.
        // Update this test intentionally if you change the weighting model.
        #expect(AppMatcher.usageCap == 50)
        #expect(AppMatcher.usageWeight == 4)
    }

    @Test func usageBonusAtCapIsLessThanPrefixScore() {
        // usageCap * usageWeight = 200, which is less than prefixMatch bonus (800).
        // This ensures heavy usage doesn't override a strong textual match.
        #expect(AppMatcher.usageCap * AppMatcher.usageWeight < 800)
    }
}

@Suite("UsageStore Tests")
struct UsageStoreTests {
    @Test @MainActor
    func recordLaunchPersistsCounts() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let entry = AppEntry(name: "Safari", fileName: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app"), bundleID: "com.apple.Safari")

        let store = UsageStore(defaults: defaults)
        store.recordLaunch(entry)
        store.recordLaunch(entry)
        #expect(store.counts[entry.id] == 2)

        let reloaded = UsageStore(defaults: defaults)
        #expect(reloaded.counts[entry.id] == 2)
    }
}
