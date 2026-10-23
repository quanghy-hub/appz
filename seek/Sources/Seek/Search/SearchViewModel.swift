import AppKit
import AppzFoundation
import Combine

private let searchLogger = AppLogger.make(category: "Search")

@MainActor
final class SearchViewModel: ObservableObject {
    @Published var query: String = "" {
        didSet { updateResults() }
    }

    @Published private(set) var results: [AppEntry] = []
    @Published var selectedIndex: Int = 0
    var onLaunched: (() -> Void)?

    private var entries: [AppEntry] = []
    private let usage: UsageStore
    private let runningProvider: @MainActor () -> [AppEntry]
    private let iconCache = NSCache<NSString, NSImage>()

    private var isBrowsing: Bool {
        query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    init(usage: UsageStore, runningProvider: @escaping @MainActor () -> [AppEntry] = { RunningApps.current() }) {
        self.usage = usage
        self.runningProvider = runningProvider
    }

    func refreshIndex() {
        Task {
            let found = await Task.detached(priority: .userInitiated) { AppScanner.scan() }.value
            entries = found
            guard !isBrowsing else { return }
            results = AppMatcher.rank(query: query, entries: entries, usage: usage.counts)
            selectedIndex = min(selectedIndex, max(results.count - 1, 0))
        }
    }

    /// Chưa gõ gì thì hiện app đang chạy; đã gõ thì tìm như cũ.
    private func updateResults() {
        results = isBrowsing
            ? runningProvider()
            : AppMatcher.rank(query: query, entries: entries, usage: usage.counts)
        selectedIndex = 0
    }

    func moveSelection(by: Int) {
        guard !results.isEmpty else { return }
        selectedIndex = min(max(selectedIndex + by, 0), results.count - 1)
    }

    func launchSelected() {
        guard results.indices.contains(selectedIndex) else { return }
        launch(results[selectedIndex])
    }

    func launch(_ entry: AppEntry) {
        NSWorkspace.shared.openApplication(at: entry.url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error {
                searchLogger.error("Launch failed for \(entry.fileName, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        usage.recordLaunch(entry)
        onLaunched?()
    }

    func revealSelected() {
        guard results.indices.contains(selectedIndex) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([results[selectedIndex].url])
        onLaunched?()
    }

    func reset() {
        query = ""
    }

    func icon(for entry: AppEntry) -> NSImage {
        let key = NSString(string: entry.url.path)
        if let cached = iconCache.object(forKey: key) {
            return cached
        }
        let image = NSWorkspace.shared.icon(forFile: entry.url.path)
        image.size = NSSize(width: 28, height: 28)
        iconCache.setObject(image, forKey: key)
        return image
    }
}
