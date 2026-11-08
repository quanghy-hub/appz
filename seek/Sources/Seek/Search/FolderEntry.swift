import Foundation

struct FolderEntry: Identifiable, Hashable, Sendable {
    let name: String
    let url: URL

    var id: String {
        url.path
    }

    /// Returns the folder's full path with the home directory abbreviated to "~".
    func displayPath(home: String) -> String {
        abbreviatedParentPath(of: url.path, home: home)
    }
}
