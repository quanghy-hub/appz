import AppzTranslation
import AppzKitTestSupport
import XCTest

/// Regression tests for Claim 1: detectLanguage must never return (from == to).
@MainActor
final class DetectLanguageTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var credentialStore: TranslationCredentialStore!

    override func setUp() {
        super.setUp()
        suiteName = "test.detectlang.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        credentialStore = TranslationCredentialStore(service: suiteName, backend: InMemorySecretBackend())
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        credentialStore = nil
        super.tearDown()
    }

    private func makeManager(target: Language) -> TranslationManager {
        let mgr = TranslationManager(
            defaults: defaults,
            credentialStore: credentialStore,
            engines: [MockTranslationEngine(name: "Mock")]
        )
        mgr.targetLanguage = target
        mgr.autoDetectLanguage = true
        return mgr
    }

    // MARK: - Regression: detected == target must never produce from == to

    /// Vietnamese text, target Vietnamese → must fallback to English.
    func testViDetectedTargetViFallsBackToEnglish() {
        let mgr = makeManager(target: .vietnamese)
        // Vietnamese diacritics guarantee regex path picks .vietnamese
        let result = mgr.detectLanguage(of: "xin chào bạn")
        XCTAssertEqual(result.from, .vietnamese, "Should detect Vietnamese")
        XCTAssertEqual(
            result.to,
            .english,
            "When detected==target==Vietnamese, fallback must be English"
        )
        XCTAssertNotEqual(result.from, result.to, "from must not equal to")
    }

    /// English text, target English → must fallback to Vietnamese.
    func testEnDetectedTargetEnFallsBackToVietnamese() {
        let mgr = makeManager(target: .english)
        // Plain ASCII text with no Vietnamese diacritics → regex path picks .english
        let result = mgr.detectLanguage(of: "hello world")
        XCTAssertEqual(result.from, .english, "Should detect English via fallback path")
        XCTAssertEqual(
            result.to,
            .vietnamese,
            "When detected==target==English, fallback must be Vietnamese"
        )
        XCTAssertNotEqual(result.from, result.to, "from must not equal to")
    }

    // MARK: - Non-collision: different detected and target → target unchanged

    func testViDetectedTargetEnKeepsEnglish() {
        let mgr = makeManager(target: .english)
        let result = mgr.detectLanguage(of: "xin chào bạn")
        XCTAssertEqual(result.from, .vietnamese)
        XCTAssertEqual(result.to, .english, "target unchanged when detected≠target")
    }

    func testEnDetectedTargetViKeepsVietnamese() {
        let mgr = makeManager(target: .vietnamese)
        let result = mgr.detectLanguage(of: "hello world")
        XCTAssertEqual(result.from, .english)
        XCTAssertEqual(result.to, .vietnamese, "target unchanged when detected≠target")
    }

    // MARK: - Fix validation: for non-vi/en languages where detected == target

    /// For any language where NLLanguageRecognizer returns a detected lang,
    /// if that detected lang == targetLanguage, the result must not be a no-op.
    /// We test this via the LanguageDetector public API + manager logic by directly
    /// verifying the invariant on `detectLanguage` output.
    func testDetectLanguageNeverReturnsNoOp() {
        // Any target language paired with Vietnamese text (guaranteed detection path):
        // since detected == .vietnamese, target != .vietnamese → no collision
        let targets = Language.allCases
        for target in targets {
            let mgr = makeManager(target: target)
            // Use Vietnamese text so NL/regex reliably returns .vietnamese
            let result = mgr.detectLanguage(of: "xin chào bạn ơi")
            XCTAssertNotEqual(
                result.from,
                result.to,
                "detectLanguage must never return from==to (target=\(target))"
            )
        }
    }

    // MARK: - nil detection fallback paths

    func testFallbackViRegexPath() {
        let mgr = makeManager(target: .english)
        // Vietnamese diacritics → regex vi→en
        let result = mgr.detectLanguage(of: "cảm ơn")
        XCTAssertEqual(result.from, .vietnamese)
        XCTAssertEqual(result.to, .english)
    }

    func testFallbackEnRegexPath() {
        let mgr = makeManager(target: .vietnamese)
        let result = mgr.detectLanguage(of: "hello")
        XCTAssertEqual(result.from, .english)
        XCTAssertEqual(result.to, .vietnamese)
    }
}
