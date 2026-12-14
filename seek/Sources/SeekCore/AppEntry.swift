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

    /// Factory for an app bundle at `url`.
    ///
    /// `name` falls back to the Finder display name (sans `.app`), then to the file name.
    /// `bundleID` is taken as given (no `Bundle` load), so callers that already know it
    /// (running apps, folder usage records) pay nothing.
    public init(bundleURL url: URL, name: String? = nil, bundleID: String? = nil) {
        let fileName = url.deletingPathExtension().lastPathComponent
        self.name = (name?.isEmpty == false ? name : nil)
            ?? Self.defaultName(for: url, fileName: fileName)
        self.fileName = fileName
        self.url = url
        self.bundleID = bundleID
        id = bundleID ?? url.path
    }

    /// Factory for an app bundle at `url` whose `Bundle` the caller already loaded
    /// (loaded once, e.g. for the ghost-bundle check), reusing it for the bundle ID.
    public init(bundleURL url: URL, bundle: Bundle?) {
        let fileName = url.deletingPathExtension().lastPathComponent
        let bundleID = bundle?.bundleIdentifier
        name = Self.defaultName(for: url, fileName: fileName)
        self.fileName = fileName
        self.url = url
        self.bundleID = bundleID
        id = bundleID ?? url.path
    }

    private static func defaultName(for url: URL, fileName: String) -> String {
        let display = FileManager.default.displayName(atPath: url.path)
        let name = display.hasSuffix(".app") ? String(display.dropLast(4)) : display
        return name.isEmpty ? fileName : name
    }
}
