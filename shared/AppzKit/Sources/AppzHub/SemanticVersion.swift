import Foundation

/// Phiên bản dạng "1.2.3" hoặc "1.2.3-beta.1", so sánh được như semver.
public struct SemanticVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public init(major: Int, minor: Int, patch: Int, prerelease: String? = nil) {
        self.major = major
        self.minor = minor
        self.patch = patch
        // Chuẩn hoá identifier số trong prerelease về dạng Int ("beta.01" -> "beta.1") để
        // `==` (chuỗi) và `<` luôn đồng thuận với nhau qua cả hai đường khởi tạo.
        self.prerelease = prerelease.flatMap { raw -> String? in
            guard !raw.isEmpty else { return nil }
            return raw.split(separator: ".", omittingEmptySubsequences: false).map { part -> String in
                let text = String(part)
                if !text.isEmpty, text.allSatisfy(\.isNumber), let value = Int(text) {
                    return String(value)
                }
                return text
            }.joined(separator: ".")
        }
    }

    /// Nhận "1.2.3", "v1.2.3", "1.2" hoặc "1.2.3-beta.1"; phần build "+..." bị bỏ qua.
    public init?(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("v") || text.hasPrefix("V") {
            text.removeFirst()
        }
        if let plus = text.firstIndex(of: "+") {
            text = String(text[..<plus])
        }
        var prerelease: String?
        if let dash = text.firstIndex(of: "-") {
            prerelease = String(text[text.index(after: dash)...])
            text = String(text[..<dash])
        }
        let parts = text.split(separator: ".")
        guard (1 ... 3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        let numbers = parts.map { Int($0) ?? -1 }
        guard numbers.allSatisfy({ $0 >= 0 }) else { return nil }
        self.init(
            major: numbers[0],
            minor: numbers.count > 1 ? numbers[1] : 0,
            patch: numbers.count > 2 ? numbers[2] : 0,
            prerelease: prerelease?.isEmpty == true ? nil : prerelease
        )
    }

    public var description: String {
        var text = "\(major).\(minor).\(patch)"
        if let prerelease {
            text += "-\(prerelease)"
        }
        return text
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major {
            return lhs.major < rhs.major
        }
        if lhs.minor != rhs.minor {
            return lhs.minor < rhs.minor
        }
        if lhs.patch != rhs.patch {
            return lhs.patch < rhs.patch
        }
        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (nil, _):
            // Bản chính thức mới hơn mọi prerelease cùng số.
            return false
        case (_, nil):
            return true
        case let (left?, right?):
            return left.compare(right, options: .numeric) == .orderedAscending
        }
    }
}
