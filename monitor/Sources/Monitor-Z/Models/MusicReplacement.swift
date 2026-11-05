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
                "Enter an absolute .app path or an http/https URL."
            case .applicationDoesNotExist:
                "The selected application does not exist."
            case .applicationRequired:
                "The replacement path must point to an .app bundle."
            case .blockedApplication:
                "Music and iTunes cannot be used as their own replacement."
            }
        }
    }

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

        let blockedBundleIdentifiers = ["com.apple.Music", "com.apple.iTunes"]
        if let bundleIdentifier = Bundle(url: applicationURL)?.bundleIdentifier,
           blockedBundleIdentifiers.contains(bundleIdentifier)
        {
            throw ValidationError.blockedApplication
        }

        return MusicReplacement(kind: .application, url: applicationURL)
    }
}
