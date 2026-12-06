import AppKit
@testable import AppzHotKey
import Foundation
import Testing

// MARK: - Deterministic RNG

/// SplitMix64: RNG tất định để chuỗi randomized test lặp lại được (cùng seed ⇒ cùng case).
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - Property tests

/// Property-based test cho `AppzShortcut`: parse/display/storage phải round-trip với MỌI keyCode 0...127
/// và các tổ hợp modifier đại diện, cộng thêm 1.000 case randomized có seed cố định.
@Suite("AppzShortcut property round-trip")
struct AppzShortcutPropertyTests {
    /// Tổ hợp modifier đại diện: rỗng, từng modifier, cặp hay dùng, đủ bộ (fn luôn nằm cuối khi chuẩn hoá).
    private static let modifierCombinations: [[AppzKeyModifier]] = [
        [],
        [.command],
        [.shift],
        [.option],
        [.control],
        [.function],
        [.command, .shift],
        [.control, .option],
        [.shift, .command, .option, .control],
        [.command, .option, .shift, .control, .function]
    ]

    /// Shortcut với nhãn "chuẩn" suy ra từ keyCode khi không có ký tự (đúng đường đi của recorder
    /// với phím không in ra ký tự), nên round-trip kiểm được cả fallback `Key(<n>)`.
    private static func canonicalShortcut(keyCode: UInt16, modifiers: [AppzKeyModifier]) -> AppzShortcut {
        AppzShortcut(
            modifiers: modifiers,
            keyCode: keyCode,
            keyLabel: AppzKeyNameResolver.label(for: keyCode, charactersIgnoringModifiers: nil)
        )
    }

    private static func randomModifiers(_ rng: inout SeededGenerator) -> [AppzKeyModifier] {
        AppzKeyModifier.allCases.filter { _ in rng.next() % 3 == 0 }
    }

    @Test("parse(displayString(shortcut)) round-trips for keyCode 0...127 × representative modifiers")
    func displayStringRoundTripsForEveryKeyCode() {
        for keyCode in UInt16(0) ... UInt16(127) {
            for modifiers in Self.modifierCombinations {
                let shortcut = Self.canonicalShortcut(keyCode: keyCode, modifiers: modifiers)
                let raw = shortcut.displayString
                guard let parsed = AppzShortcut.parse(raw) else {
                    Issue.record("displayString '\(raw)' did not parse (keyCode \(keyCode), modifiers \(modifiers))")
                    continue
                }

                #expect(parsed.keyCode == keyCode, "keyCode mismatch for '\(raw)'")
                #expect(parsed.modifiers == shortcut.modifiers, "modifier order/normalization mismatch for '\(raw)'")
                #expect(parsed.keyLabel == shortcut.keyLabel, "label mismatch for '\(raw)'")
                // Nhãn chuẩn phải ổn định: parse lại displayString của kết quả vẫn ra đúng chuỗi đó.
                #expect(parsed.displayString == raw, "displayString not canonical for '\(raw)'")
                #expect(AppzShortcut.parse(parsed.storageString) == parsed, "storageString round-trip failed for '\(raw)'")
            }
        }
    }

    @Test("parse(storageString(shortcut)) round-trips for keyCode 0...127 × representative modifiers")
    func storageStringRoundTripsForEveryKeyCode() {
        for keyCode in UInt16(0) ... UInt16(127) {
            for modifiers in Self.modifierCombinations {
                let shortcut = Self.canonicalShortcut(keyCode: keyCode, modifiers: modifiers)
                let raw = shortcut.storageString
                #expect(AppzShortcut.parse(raw) == shortcut, "storageString '\(raw)' did not round-trip")
                #expect(AppzShortcut.parse(shortcut.displayString) == shortcut, "displayString form failed for '\(raw)'")
            }
        }
    }

    @Test("canonical key label is a fixed point of parse")
    func canonicalLabelIsStable() {
        for keyCode in UInt16(0) ... UInt16(127) {
            let label = AppzKeyNameResolver.label(for: keyCode, charactersIgnoringModifiers: nil)
            let token = label.lowercased()
            #expect(AppzKeyNameResolver.label(for: keyCode, token: token) == label, "label '\(label)' not stable")
            // Nhãn phải parse ngược đúng keyCode gốc (kể cả phím không có ký tự: "Key(<n>)").
            #expect(AppzKeyNameResolver.keyCode(for: token) == keyCode, "token '\(token)' maps to wrong keyCode")
        }
    }

    @Test("fixed-seed randomized sequence (1,000 cases) always round-trips")
    func seededRandomRoundTrip() {
        var rng = SeededGenerator(seed: 0x5EED_0A9C_2024_0001)
        for caseIndex in 0 ..< 1000 {
            let keyCode = UInt16(rng.next() % 128)
            let shortcut = Self.canonicalShortcut(keyCode: keyCode, modifiers: Self.randomModifiers(&rng))
            let raw = Bool.random(using: &rng) ? shortcut.displayString : shortcut.storageString
            guard let parsed = AppzShortcut.parse(raw) else {
                Issue.record("case \(caseIndex): '\(raw)' did not parse (keyCode \(keyCode))")
                continue
            }
            #expect(parsed == shortcut, "case \(caseIndex): '\(raw)' parsed to \(parsed)")
            #expect(AppzShortcut.parse(parsed.displayString) == parsed, "case \(caseIndex): not canonical")
        }
    }

    @Test("fixed-seed randomized sequence (1,000 tokens): unknown tokens return nil")
    func seededUnknownTokensReturnNil() {
        var rng = SeededGenerator(seed: 0x5EED_0BEE_F00D_0002)
        let alphabet = Array("abcxyz0123456789hypermetaunknown🌐-[]=#@!*")
        var rejected = 0

        for _ in 0 ..< 1000 {
            let length = 1 + Int(rng.next() % 6)
            let token = String(
                (0 ..< length).map { _ in alphabet[Int(rng.next() % UInt64(alphabet.count))] }
            )
            // Bỏ qua token tình cờ là tên phím/modifier hợp lệ (ví dụ "-", "a", "🌐") và token chứa
            // alias mà `parse` tự thay thế ("alt"/"cmd"/"ctrl") — những token đó không còn là "lạ".
            let lowered = token.lowercased()
            let containsAlias = ["alt", "cmd", "ctrl"].contains { lowered.contains($0) }
            guard !containsAlias, AppzKeyNameResolver.keyCode(for: token) == nil, AppzKeyModifier(token: token) == nil else {
                continue
            }

            #expect(AppzShortcut.parse("command+\(token)") == nil, "unknown token '\(token)' must not parse")
            #expect(AppzShortcut.parse(token) == nil, "unknown token '\(token)' must not parse alone")
            rejected += 1
        }

        // Seed cố định phải sinh ra nhiều token lạ, nếu không test sẽ "xanh rỗng".
        #expect(rejected > 500, "expected most random tokens to be rejected, got \(rejected)")
    }

    @Test("unknown modifier/key tokens return nil instead of being silently dropped")
    func unknownTokensReturnNil() {
        for raw in ["cmd+hyper+a", "hyper", "cmd+key(abc)", "", "   ", "command+", "⌘+", "cmd+ctrl+wat+"] {
            #expect(AppzShortcut.parse(raw) == nil, "'\(raw)' must not parse")
        }
        // Global hotkey còn yêu cầu key + ít nhất một modifier Carbon hợp lệ.
        #expect(AppzShortcut.parseGlobalHotKey("a") == nil)
        #expect(AppzShortcut.parseGlobalHotKey("fn+a") == nil)
        #expect(AppzShortcut.parseGlobalHotKey("cmd+a")?.keyCode == 0)
    }
}
