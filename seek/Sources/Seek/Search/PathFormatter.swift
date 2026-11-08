import Foundation

enum PathFormatter {
    /// Wraps `path` in single quotes, escaping any embedded single quotes as `'\''`.
    /// Every path is quoted for predictability, even those with no special characters.
    static func shellQuoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
