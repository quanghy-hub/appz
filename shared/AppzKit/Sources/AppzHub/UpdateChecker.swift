import Foundation

/// Thông tin một bản mới tìm thấy.
public struct UpdateInfo: Sendable, Equatable {
    public let version: SemanticVersion
    public let tag: String
    public let releaseNotes: String?
    public let downloadURL: URL

    public init(version: SemanticVersion, tag: String, releaseNotes: String?, downloadURL: URL) {
        self.version = version
        self.tag = tag
        self.releaseNotes = releaseNotes
        self.downloadURL = downloadURL
    }
}

public enum UpdateCheckResult: Sendable, Equatable {
    case upToDate(current: SemanticVersion)
    case updateAvailable(UpdateInfo)
    /// Không có release nào khớp app (hoặc repo chưa phát hành bản chính thức).
    case noMatchingRelease
    /// Repo riêng tư hoặc không tồn tại: cần token GitHub.
    case authenticationRequired
    case failed(String)
}

/// Lỗi riêng của updater để UI phân biệt ca cần token.
public enum HubUpdateError: LocalizedError, Equatable {
    case repositoryNotFound
    case httpStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .repositoryNotFound:
            "Không thấy repo. Nếu repo riêng tư, cần token GitHub."
        case let .httpStatus(code):
            "GitHub trả về lỗi \(code)."
        }
    }
}

/// Nguồn lấy danh sách release; tách protocol để test không cần mạng.
public protocol ReleaseFetching: Sendable {
    func releases(owner: String, repo: String) async throws -> [GitHubRelease]
    /// Lấy một trang release (mặc định hiện thực qua `releases(owner:repo:)` cho trang 1,
    /// trang sau trả rỗng) để `UpdateChecker` lật tối đa 5 trang của repo dùng chung mà
    /// không phá các conformer hiện có.
    func releases(owner: String, repo: String, page: Int) async throws -> [GitHubRelease]
}

public extension ReleaseFetching {
    func releases(owner: String, repo: String, page: Int) async throws -> [GitHubRelease] {
        guard page == 1 else { return [] }
        return try await releases(owner: owner, repo: repo)
    }
}

public struct GitHubReleaseClient: ReleaseFetching {
    private let session: URLSession
    private let token: String?

    public init(session: URLSession = .shared, token: String? = nil) {
        self.session = session
        self.token = token
    }

    public func releases(owner: String, repo: String) async throws -> [GitHubRelease] {
        try await releases(owner: owner, repo: repo, page: 1)
    }

    public func releases(owner: String, repo: String, page: Int) async throws -> [GitHubRelease] {
        guard let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases?per_page=30&page=\(page)") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("AppzHub", forHTTPHeaderField: "User-Agent")
        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.timeoutInterval = 15
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        if http.statusCode == 404 {
            throw HubUpdateError.repositoryNotFound
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw HubUpdateError.httpStatus(http.statusCode)
        }
        return try JSONDecoder().decode([GitHubRelease].self, from: data)
    }
}

public struct UpdateChecker: Sendable {
    public let owner: String
    public let repo: String
    public let currentVersion: SemanticVersion
    /// Tiền tố tag của app trong monorepo, ví dụ "dictation-z-"; nil = xét mọi release.
    public let tagPrefix: String?

    private let fetcher: any ReleaseFetching
    /// Đã có token GitHub được lưu/áp dụng cho lần kiểm tra này. 404 khi đã có token nghĩa là
    /// repo không tồn tại (không phải "chưa có token"): token được lưu trong Keychain theo
    /// signing identity của từng app, nên token của app khác không đọc sang app này được.
    private let hasSavedToken: Bool

    /// Dùng client GitHub thật; truyền token khi repo riêng tư.
    public init(
        owner: String,
        repo: String,
        currentVersion: SemanticVersion,
        tagPrefix: String? = nil,
        token: String? = nil
    ) {
        self.init(
            owner: owner,
            repo: repo,
            currentVersion: currentVersion,
            tagPrefix: tagPrefix,
            fetcher: GitHubReleaseClient(token: token),
            hasSavedToken: token?.isEmpty == false
        )
    }

    /// Dùng nguồn release tự cung cấp (test hoặc cache).
    public init(
        owner: String,
        repo: String,
        currentVersion: SemanticVersion,
        tagPrefix: String? = nil,
        fetcher: any ReleaseFetching,
        hasSavedToken: Bool = false
    ) {
        self.owner = owner
        self.repo = repo
        self.currentVersion = currentVersion
        self.tagPrefix = tagPrefix
        self.fetcher = fetcher
        self.hasSavedToken = hasSavedToken
    }

    public func check() async -> UpdateCheckResult {
        do {
            // Repo dùng chung của cả hệ Appz: release của app này có thể nằm ngoài trang đầu.
            // Lật tối đa 5 trang x 30, dừng khi gặp release khớp tiền tố tag (hoặc hết trang).
            var releases: [GitHubRelease] = []
            for page in 1 ... 5 {
                let pageReleases = try await fetcher.releases(owner: owner, repo: repo, page: page)
                releases.append(contentsOf: pageReleases)
                if pageReleases.count < 30 || Self.hasCandidate(pageReleases, tagPrefix: tagPrefix) {
                    break
                }
            }
            return Self.evaluate(releases, currentVersion: currentVersion, tagPrefix: tagPrefix)
        } catch HubUpdateError.repositoryNotFound {
            // 404 khi đã có token được lưu: repo thực sự không tồn tại/không truy cập được.
            // (Chia sẻ token giữa các app bị giới hạn bởi ACL Keychain theo signing identity,
            // nên "đã lưu token" ở đây là token mà chính app này đọc được.)
            return hasSavedToken
                ? .failed("Không thấy repo trên GitHub (404).")
                : .authenticationRequired
        } catch {
            return .failed(Self.message(for: error))
        }
    }

    /// Trang này có release ứng viên cho app (không draft/prerelease, khớp tiền tố, parse được
    /// thành phiên bản) hay không — điều kiện dừng sớm khi lật trang.
    private static func hasCandidate(_ releases: [GitHubRelease], tagPrefix: String?) -> Bool {
        releases.contains { release in
            guard !release.draft, !release.prerelease else { return false }
            var tag = release.tagName
            if let tagPrefix {
                guard tag.hasPrefix(tagPrefix) else { return false }
                tag.removeFirst(tagPrefix.count)
            }
            return SemanticVersion(tag) != nil
        }
    }

    /// Quyết định có bản mới hay không; thuần logic để test trực tiếp.
    public static func evaluate(
        _ releases: [GitHubRelease],
        currentVersion: SemanticVersion,
        tagPrefix: String?
    ) -> UpdateCheckResult {
        let candidates: [(SemanticVersion, GitHubRelease)] = releases.compactMap { release in
            guard !release.draft, !release.prerelease else { return nil }
            var tag = release.tagName
            if let tagPrefix {
                guard tag.hasPrefix(tagPrefix) else { return nil }
                tag.removeFirst(tagPrefix.count)
            }
            guard let version = SemanticVersion(tag) else { return nil }
            return (version, release)
        }
        guard let best = candidates.max(by: { $0.0 < $1.0 }) else {
            return .noMatchingRelease
        }
        guard best.0 > currentVersion else {
            return .upToDate(current: currentVersion)
        }
        guard let url = URL(string: best.1.htmlURL) else {
            return .failed("Liên kết bản phát hành không hợp lệ.")
        }
        return .updateAvailable(UpdateInfo(
            version: best.0,
            tag: best.1.tagName,
            releaseNotes: best.1.body,
            downloadURL: url
        ))
    }

    private static func message(for error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost:
                return "Không có kết nối mạng."
            case .timedOut:
                return "Kiểm tra cập nhật quá lâu, thử lại sau."
            default:
                return "Không kiểm tra được cập nhật (\(urlError.code.rawValue))."
            }
        }
        return "Không kiểm tra được cập nhật: \(error.localizedDescription)"
    }
}
