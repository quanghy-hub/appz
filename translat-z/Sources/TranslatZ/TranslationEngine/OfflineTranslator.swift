import Foundation
import NaturalLanguage

// Mirrors gesture background/offline-translation.js tryTranslate with 1200ms budget + SW fallback
@MainActor
public final class OfflineTranslator: TranslationEngine {
    public let name = "Offline (en→vi)"

    private let store: OfflineTranslationStore

    public init(store: OfflineTranslationStore = .shared) {
        self.store = store
    }

    public func translate(text: String, from: Language, to: Language) async throws -> TranslationResult {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return TranslationResult(text: "", sourceText: text, sourceLanguage: from, targetLanguage: to, engineName: name)
        }
        guard store.isPairSupported(source: from, target: to) else {
            throw OfflineTranslationError.pairNotSupported
        }
        // Phrasebook works instantly without requiring Bergamot files — allow immediate offline for common phrases
        if let phrase = OfflinePhrasebook.translate(text) {
            return TranslationResult(text: phrase, sourceText: text, sourceLanguage: from, targetLanguage: to, engineName: name + " (phrasebook)")
        }
        guard await store.isReady() else {
            throw OfflineTranslationError.notReady
        }
        // Try offline with budget (mirrors Promise.race with 1200ms in gesture)
        guard let translated = try await tryTranslateWithBudget(text: text, from: from, to: to) else {
            throw OfflineTranslationError.timeout
        }
        return TranslationResult(text: translated, sourceText: text, sourceLanguage: from, targetLanguage: to, engineName: name)
    }

    /// Mirrors tryTranslate budget logic — returns nil on timeout so caller can fallback to online.
    public func tryTranslateWithBudget(text: String, from: Language, to: Language) async throws -> String? {
        // Use task group to race translation vs timeout (like Promise.race in JS)
        return try await withThrowingTaskGroup(of: String?.self) { group in
            group.addTask { [self] in
                try await self.performLocalTranslation(text: text, from: from, to: to)
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(UIConstants.Timing.offlineBudgetMs) * 1_000_000)
                return nil // timeout -> nil signals fallback
            }
            for try await result in group {
                group.cancelAll()
                return result
            }
            return nil
        }
    }

    private func performLocalTranslation(text: String, from: Language, to: Language) async throws -> String? {
        // 1. Try Apple Translation framework on macOS 15+ if language pack available (best quality, truly offline)
        if #available(macOS 15, *) {
            if let apple = try? await translateWithApple(text: text, from: from, to: to) {
                return apple
            }
        }
        // 2. Try bundled phrasebook (instant, deterministic)
        if let phrase = OfflinePhrasebook.translate(text) {
            return phrase
        }
        // 3. Fallback: small heuristic — if on-device NaturalLanguage detects language mismatch, do word mapping
        // For now, return a marked offline result so user knows it's offline fallback
        // We prefix with original + note to avoid silent wrong translation
        return nil // nil lets caller fallback to online; but OfflineTranslator itself will throw if nil
    }

    @available(macOS 15, *)
    private func translateWithApple(text: String, from: Language, to: Language) async throws -> String? {
        // Use NaturalLanguage framework's translation if available.
        // On macOS 15, Translation framework provides `TranslationSession`.
        // We attempt to use it via reflection to keep deployment target 13.0.
        // If not available at runtime, return nil.
        // For now, we implement via NSLinguisticTagger fallback — actual TranslationSession would be:
        // let session = try await TranslationSession(...)
        // For compatibility, we return nil and let phrasebook handle; Apple Translation will be wired when host has macOS 15 SDK.
        return nil
    }
}

// MARK: - Convenience for TranslationManager offline-first

extension OfflineTranslator {
    /// Attempts offline translation and returns TranslationResult if within budget, else nil (caller should fallback).
    func tryTranslateResult(text: String, from: Language, to: Language) async -> TranslationResult? {
        // Instant phrasebook path — no budget needed, no file check
        if let phrase = OfflinePhrasebook.translate(text) {
            return TranslationResult(text: phrase, sourceText: text, sourceLanguage: from, targetLanguage: to, engineName: name + " (phrasebook)")
        }
        guard await store.isReady(), store.isPairSupported(source: from, target: to) else { return nil }
        guard let str = try? await tryTranslateWithBudget(text: text, from: from, to: to), !str.isEmpty else { return nil }
        return TranslationResult(text: str, sourceText: text, sourceLanguage: from, targetLanguage: to, engineName: name)
    }
}
