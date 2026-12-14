import AppzTranslation
import Foundation

extension Language {
    /// Localized display name for pickers and panel controls.
    ///
    /// `Language.name` from AppzTranslation is the stable English label; the raw value is the
    /// stable identifier, so mapping through it keeps this exhaustive-safe for future cases.
    var localizedName: String {
        switch rawValue {
        case "en": L10n.string("language.name.english")
        case "vi": L10n.string("language.name.vietnamese")
        case "zh-CHS": L10n.string("language.name.chinese")
        default: name
        }
    }
}
