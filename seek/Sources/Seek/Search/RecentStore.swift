import Foundation

@MainActor
final class RecentStore {
    static let maxCount = 50

    let defaults: UserDefaults
    let key: String
    private(set) var paths: [String]

    init(defaults: UserDefaults = .standard, key: String) {
        self.defaults = defaults
        self.key = key
        let stored = defaults.stringArray(forKey: key) ?? []
        var seen = Set<String>()
        var unique: [String] = []
        for path in stored where seen.insert(path).inserted {
            unique.append(path)
            if unique.count == Self.maxCount {
                break
            }
        }
        paths = unique
    }

    func record(_ path: String) {
        guard !path.isEmpty else { return }
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)
        if paths.count > Self.maxCount {
            paths = Array(paths.prefix(Self.maxCount))
        }
        defaults.set(paths, forKey: key)
    }
}
