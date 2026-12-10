import Foundation

/// Resolves the bundle that owns the compiled `Localizable.xcstrings` catalog.
///
/// In the app this is `TranslatZ.app` (the catalog ships as `en.lproj`/`vi.lproj`).
/// Unit tests compile the app sources straight into the test bundle, so the same
/// lookup returns the test bundle and the catalog's translations stay testable.
private final class L10nBundleToken {}

/// Typed façade for every user-facing string.
///
/// Keys are stable, dotted identifiers that live in `Resources/Localizable.xcstrings`
/// (English is the source language, Vietnamese is translated). Never inline user-facing
/// copy: add a key to the catalog and look it up here instead.
public enum L10n {
    /// Bundle that contains the compiled string catalog (app or test bundle).
    public static let bundle = Bundle(for: L10nBundleToken.self)

    /// Localized value for `key`. Falls back to the key when a translation is missing.
    public static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: bundle)
    }

    /// Localized format string filled with `arguments` (keys carry the placeholders).
    public static func format(_ key: String.LocalizationValue, _ arguments: CVarArg...) -> String {
        String(format: string(key), arguments: arguments)
    }
}
