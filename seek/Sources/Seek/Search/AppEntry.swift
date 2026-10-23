import Foundation

struct AppEntry: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let fileName: String
    let url: URL
    let bundleID: String?

    init(name: String, fileName: String, url: URL, bundleID: String?) {
        self.name = name
        self.fileName = fileName
        self.url = url
        self.bundleID = bundleID
        self.id = bundleID ?? url.path
    }
}
