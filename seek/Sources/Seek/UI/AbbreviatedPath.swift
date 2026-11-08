import Foundation

/// Returns the path of the parent directory of `path`, abbreviating
/// `home` to `"~"` exactly as the original `SearchRow.parentPath` computed property did.
///
/// Behaviour preserved from the original code:
/// - If the parent path equals `home` exactly  → `"~"`
/// - If the parent path starts with `home + "/"` → `"~" + remainder`
/// - Otherwise                                   → the raw parent path string
///
/// - Parameters:
///   - path: The full path of a file or bundle (e.g. `/Applications/Safari.app`).
///   - home: The home directory string (e.g. from `NSHomeDirectory()`).
func abbreviatedParentPath(of path: String, home: String) -> String {
    // Derive the parent directory path the same way as the original:
    //   entry.url.deletingLastPathComponent().path
    // Here we receive `path` already as that string.
    if path == home {
        return "~"
    }
    if path.hasPrefix(home + "/") {
        return "~" + String(path.dropFirst(home.count))
    }
    return path
}
