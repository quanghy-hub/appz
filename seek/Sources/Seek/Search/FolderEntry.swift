import Foundation

struct FolderEntry: Identifiable, Hashable, Sendable {
    let name: String
    let url: URL
    let isDirectory: Bool
    let normalizedName: String
    let nameInitials: String
    let normalizedPath: String

    init(name: String, url: URL, isDirectory: Bool = true) {
        self.name = name
        self.url = url
        self.isDirectory = isDirectory
        let normName = AppMatcher.normalize(name)
        normalizedName = normName
        let words = normName.split { $0 == " " || $0 == "-" || $0 == "_" || $0 == "." }
        nameInitials = String(words.compactMap(\.first))
        normalizedPath = AppMatcher.normalize(url.path)
    }

    var id: String {
        url.path
    }

    /// Returns the folder's full path with the home directory abbreviated to "~".
    func displayPath(home: String) -> String {
        abbreviatedParentPath(of: url.path, home: home)
    }
}
