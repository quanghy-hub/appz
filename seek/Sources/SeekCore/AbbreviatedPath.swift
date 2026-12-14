import Foundation

/// Pure path abbreviation shared by the UI rows and folder matching.
public enum AbbreviatedPath {
    /// Returns `path` with `home` abbreviated to `"~"`:
    /// - `path == home` → `"~"`
    /// - `path` under `home + "/"` → `"~" + remainder`
    /// - otherwise → `path` unchanged
    public static func abbreviatedPath(_ path: String, home: String) -> String {
        if path == home {
            return "~"
        }
        if path.hasPrefix(home + "/") {
            return "~" + String(path.dropFirst(home.count))
        }
        return path
    }
}
