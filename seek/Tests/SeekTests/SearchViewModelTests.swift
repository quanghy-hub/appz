import Foundation
import Testing
@testable import Seek

@MainActor
@Suite("SearchViewModel")
struct SearchViewModelTests {
    private let running = [
        AppEntry(name: "Finder", fileName: "Finder", url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), bundleID: "com.apple.finder"),
        AppEntry(name: "Safari", fileName: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app"), bundleID: "com.apple.Safari")
    ]

    @MainActor
    private struct Fixture {
        let viewModel: SearchViewModel
        let suite: String
        let defaults: UserDefaults

        func cleanUp() {
            defaults.removePersistentDomain(forName: suite)
        }
    }

    private func makeFixture() throws -> Fixture {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let apps = running
        let viewModel = SearchViewModel(usage: UsageStore(defaults: defaults), runningProvider: { apps })
        return Fixture(viewModel: viewModel, suite: suite, defaults: defaults)
    }

    @Test func resetShowsRunningApps() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let viewModel = fixture.viewModel

        viewModel.reset()
        #expect(viewModel.results.map(\.name) == ["Finder", "Safari"])
    }

    @Test func whitespaceQueryStillShowsRunningApps() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let viewModel = fixture.viewModel

        viewModel.query = "   "
        #expect(viewModel.results.map(\.name) == ["Finder", "Safari"])
    }

    @Test func typedQueryUsesMatcherNotRunningApps() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanUp() }
        let viewModel = fixture.viewModel

        // Chưa refreshIndex nên danh sách app cài sẵn còn trống: gõ chữ phải không trả về app đang chạy.
        viewModel.query = "saf"
        #expect(viewModel.results.isEmpty)
    }
}
