import Foundation

/// Thông tin phiên bản của app, đọc từ Info.plist.
public struct AppMetadata: Sendable, Equatable {
    public let name: String
    public let bundleIdentifier: String
    public let versionString: String
    public let build: String

    public init(name: String, bundleIdentifier: String, versionString: String, build: String) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.versionString = versionString
        self.build = build
    }

    /// Đọc metadata của bundle hiện tại; giá trị thiếu được thay bằng nhãn an toàn.
    public static func current(bundle: Bundle = .main) -> AppMetadata {
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "App"
        return AppMetadata(
            name: name,
            bundleIdentifier: bundle.bundleIdentifier ?? "unknown",
            versionString: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0",
            build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        )
    }

    public var semanticVersion: SemanticVersion? {
        SemanticVersion(versionString)
    }

    /// Dạng hiển thị "1.2.0 (42)".
    public var versionLine: String {
        "\(versionString) (\(build))"
    }
}
