import Foundation

struct MusicReplacement: Equatable {
    enum Kind: Equatable {
        case application
        case website
    }

    enum ValidationError: LocalizedError, Equatable {
        case unsupportedValue
        case applicationDoesNotExist
        case applicationRequired
        case blockedApplication

        var errorDescription: String? {
            switch self {
            case .unsupportedValue:
                "Nhập đường dẫn .app tuyệt đối hoặc URL http/https."
            case .applicationDoesNotExist:
                "Ứng dụng đã chọn không tồn tại."
            case .applicationRequired:
                "Đường dẫn thay thế phải trỏ tới một gói .app."
            case .blockedApplication:
                "Không thể dùng Music hoặc iTunes làm ứng dụng thay thế cho chính chúng."
            }
        }
    }

    /// Apple Music / iTunes bundle identifiers the blocker terminates (and rejects as replacements).
    /// Single definition shared by MusicReplacement.parse and MusicBlockerService.
    static let blockedBundleIdentifiers: Set<String> = ["com.apple.Music", "com.apple.iTunes"]

    let kind: Kind
    let url: URL

    var storedValue: String {
        switch kind {
        case .application:
            url.path
        case .website:
            url.absoluteString
        }
    }

    static func parse(_ value: String, fileManager: FileManager = .default) throws -> MusicReplacement? {
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedValue.isEmpty else { return nil }

        if let website = URL(string: trimmedValue),
           let scheme = website.scheme?.lowercased(),
           ["http", "https"].contains(scheme),
           website.host != nil
        {
            return MusicReplacement(kind: .website, url: website)
        }

        guard trimmedValue.hasPrefix("/") else {
            throw ValidationError.unsupportedValue
        }

        // Resolve symlinks so the validation is performed on the real filesystem object.
        let applicationURL = URL(fileURLWithPath: trimmedValue)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        // Require: path exists, is a directory, has .app extension, and has a readable bundle identifier
        // (unsigned apps are allowed; we do not require a code signature).
        guard fileManager.fileExists(atPath: applicationURL.path, isDirectory: &isDirectory) else {
            throw ValidationError.applicationDoesNotExist
        }
        guard isDirectory.boolValue, applicationURL.pathExtension.lowercased() == "app",
              Bundle(url: applicationURL)?.bundleIdentifier != nil
        else {
            throw ValidationError.applicationRequired
        }

        if let bundleIdentifier = Bundle(url: applicationURL)?.bundleIdentifier,
           Self.blockedBundleIdentifiers.contains(bundleIdentifier)
        {
            throw ValidationError.blockedApplication
        }

        return MusicReplacement(kind: .application, url: applicationURL)
    }
}
