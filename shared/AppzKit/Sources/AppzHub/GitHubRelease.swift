import Foundation

/// Một bản phát hành GitHub, chỉ giữ các trường updater cần.
public struct GitHubRelease: Decodable, Sendable, Equatable {
    public let tagName: String
    public let name: String?
    public let body: String?
    public let htmlURL: String
    public let publishedAt: String?
    public let draft: Bool
    public let prerelease: Bool

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case publishedAt = "published_at"
        case draft
        case prerelease
    }

    public init(
        tagName: String,
        name: String? = nil,
        body: String? = nil,
        htmlURL: String,
        publishedAt: String? = nil,
        draft: Bool = false,
        prerelease: Bool = false
    ) {
        self.tagName = tagName
        self.name = name
        self.body = body
        self.htmlURL = htmlURL
        self.publishedAt = publishedAt
        self.draft = draft
        self.prerelease = prerelease
    }
}
