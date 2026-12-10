import Foundation

public struct AppEntry: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let fileName: String
    public let url: URL
    public let bundleID: String?

    public init(name: String, fileName: String, url: URL, bundleID: String?) {
        self.name = name
        self.fileName = fileName
        self.url = url
        self.bundleID = bundleID
        id = bundleID ?? url.path
    }
}
