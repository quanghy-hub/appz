import XCTest

/// Minimal view of `Localizable.xcstrings` used by the coverage tests.
private struct LocalizationCatalog {
    struct Unit {
        let state: String
        let value: String
    }

    let sourceLanguage: String
    let strings: [String: [String: Unit]]
}

/// Guards the string catalog: every key the UI looks up must be translated for both locales,
/// and both localizations must compile into the bundle that ships the app.
///
/// Developer debug UI (`UI/DevTools`, the AI UI Debug panel) is intentionally excluded:
/// it is internal tooling and stays English-only.
final class LocalizationCoverageTests: XCTestCase {
    private static let expectedLocales = ["en", "vi"]
    private static let excludedSourceDirectories = ["DevTools"]

    // MARK: - Locations

    /// `.../translat-z` — derived from this file's path at compile time.
    private var packageRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // UI
            .deletingLastPathComponent() // TranslatZTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // translat-z
    }

    private var sourceDirectory: URL {
        packageRoot.appendingPathComponent("Sources/TranslatZ")
    }

    private var catalogURL: URL {
        sourceDirectory.appendingPathComponent("Resources/Localizable.xcstrings")
    }

    /// UI sources plus the menu/app entry points that build user-facing menu titles.
    private func scannedSourceFiles() throws -> [URL] {
        let fm = FileManager.default
        var files: [URL] = [sourceDirectory.appendingPathComponent("AppMenuBuilder.swift")]

        let enumerator = fm.enumerator(at: sourceDirectory.appendingPathComponent("UI"), includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let relativePath = url.path.replacingOccurrences(of: sourceDirectory.path, with: "")
            guard !Self.excludedSourceDirectories.contains(where: { relativePath.contains("/\($0)/") }) else { continue }
            files.append(url)
        }
        return files
    }

    // MARK: - Catalog

    private func loadCatalog() throws -> LocalizationCatalog {
        let data = try Data(contentsOf: catalogURL)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let sourceLanguage = try XCTUnwrap(json["sourceLanguage"] as? String, "catalog is missing sourceLanguage")
        let rawStrings = try XCTUnwrap(json["strings"] as? [String: Any], "catalog is missing strings")

        var strings: [String: [String: LocalizationCatalog.Unit]] = [:]
        for (key, rawEntry) in rawStrings {
            guard let entry = rawEntry as? [String: Any],
                  let localizations = entry["localizations"] as? [String: Any]
            else {
                strings[key] = [:]
                continue
            }
            var units: [String: LocalizationCatalog.Unit] = [:]
            for (locale, rawLocalization) in localizations {
                guard let localization = rawLocalization as? [String: Any],
                      let stringUnit = localization["stringUnit"] as? [String: Any],
                      let value = stringUnit["value"] as? String
                else { continue }
                units[locale] = LocalizationCatalog.Unit(state: stringUnit["state"] as? String ?? "", value: value)
            }
            strings[key] = units
        }
        return LocalizationCatalog(sourceLanguage: sourceLanguage, strings: strings)
    }

    /// Every `L10n.string("…")` / `L10n.format("…")` key used by user-facing code.
    private func localizedKeysInSources() throws -> [String: [String]] {
        let pattern = try NSRegularExpression(pattern: #"L10n\.(?:string|format)\(\s*"((?:[^"\\]|\\.)*)""#)
        var keys: [String: [String]] = [:]

        for file in try scannedSourceFiles() {
            let source = try String(contentsOf: file, encoding: .utf8)
            let range = NSRange(source.startIndex..., in: source)
            for match in pattern.matches(in: source, range: range) {
                guard let keyRange = Range(match.range(at: 1), in: source) else { continue }
                keys[String(source[keyRange]), default: []].append(file.lastPathComponent)
            }
        }
        return keys
    }

    // MARK: - Tests

    func testCatalogUsesEnglishAsSourceLanguage() throws {
        let catalog = try loadCatalog()
        XCTAssertEqual(catalog.sourceLanguage, "en")
        XCTAssertGreaterThan(catalog.strings.count, 50, "catalog looks truncated")
    }

    func testEveryCatalogKeyHasEnglishAndVietnameseTranslations() throws {
        let catalog = try loadCatalog()
        var missing: [String] = []

        for (key, units) in catalog.strings {
            for locale in Self.expectedLocales {
                guard let unit = units[locale] else {
                    missing.append("\(key) [\(locale): no entry]")
                    continue
                }
                if unit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    missing.append("\(key) [\(locale): empty value]")
                } else if unit.state != "translated" {
                    missing.append("\(key) [\(locale): state \(unit.state)]")
                }
            }
        }

        XCTAssertTrue(missing.isEmpty, "Localizable.xcstrings is incomplete:\n" + missing.sorted().joined(separator: "\n"))
    }

    func testEveryKeyUsedInUserFacingSourcesExistsInCatalog() throws {
        let catalog = try loadCatalog()
        let usedKeys = try localizedKeysInSources()
        XCTAssertFalse(usedKeys.isEmpty, "source scan found no localization call sites")

        var problems: [String] = []
        for (key, files) in usedKeys.sorted(by: { $0.key < $1.key }) {
            guard let units = catalog.strings[key] else {
                problems.append("\(key) used in \(Set(files).sorted().joined(separator: ", ")) has no catalog entry")
                continue
            }
            for locale in Self.expectedLocales where units[locale]?.value.isEmpty != false {
                problems.append("\(key) has no \(locale) translation")
            }
        }

        XCTAssertTrue(problems.isEmpty, "Unlocalized UI keys:\n" + problems.joined(separator: "\n"))
    }

    func testCompiledCatalogShipsEveryKeyForBothLocales() throws {
        let bundle = L10n.bundle
        for locale in Self.expectedLocales {
            XCTAssertTrue(
                bundle.localizations.contains(locale),
                "\(locale).lproj missing from \(bundle.bundlePath) — localizations: \(bundle.localizations)"
            )
            XCTAssertNotNil(
                bundle.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: locale),
                "no compiled Localizable.strings for \(locale)"
            )
        }

        let catalog = try loadCatalog()
        let english = try compiledStrings(for: "en")
        let vietnamese = try compiledStrings(for: "vi")

        for key in catalog.strings.keys {
            XCTAssertNotNil(english[key], "en.lproj is missing \(key)")
            XCTAssertNotNil(vietnamese[key], "vi.lproj is missing \(key)")
        }
        XCTAssertEqual(Set(english.keys), Set(vietnamese.keys), "locales ship different key sets")
    }

    func testVietnameseIsActuallyTranslated() throws {
        let english = try compiledStrings(for: "en")
        let vietnamese = try compiledStrings(for: "vi")

        // Brand names and unit symbols stay identical on purpose; the rest must differ.
        let intentionallyIdentical: Set = [
            "menu.clipz", "settings.tab.translatz", "settings.tab.clipz", "settings.tab.api",
            "settings.unit.points", "settings.value.points %lld", "settings.api.appId",
            "settings.api.appKey", "action.help.ocr", "action.help.google", "offline.label.glue",
            "offline.label.wasm"
        ]
        let untranslated = english.filter { key, value in
            !intentionallyIdentical.contains(key) && vietnamese[key] == value
        }
        XCTAssertTrue(untranslated.isEmpty, "vi translations identical to English: \(untranslated.keys.sorted())")
    }

    // MARK: - Helpers

    private func compiledStrings(for locale: String) throws -> [String: String] {
        let path = try XCTUnwrap(
            L10n.bundle.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: locale),
            "missing compiled \(locale) strings"
        )
        return try XCTUnwrap(
            NSDictionary(contentsOfFile: path) as? [String: String],
            "unreadable compiled \(locale) strings at \(path)"
        )
    }
}
