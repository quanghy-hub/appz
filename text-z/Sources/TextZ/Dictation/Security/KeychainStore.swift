import AppzFoundation
import Foundation

/// API key lưu trong Keychain, không bao giờ vào UserDefaults hay file log.
///
/// Lỗi Keychain là lỗi thật: mọi OSStatus (trừ `errSecItemNotFound`, coi là "chưa có key")
/// đều được ghi vào `DebugLog` để không âm thầm tắt engine. Giá trị key không bao giờ được log.
enum KeychainStore {
    private static let keychain = AppzKeychain(
        service: "com.best.textz",
        log: { message in DebugLog.write(message) }
    )
    /// Service cũ của Dictation-Z; key còn sót ở đây được chuyển sang `keychain` khi đọc.
    private static let legacyKeychain = AppzKeychain(
        service: "com.best.dictationz",
        log: { message in DebugLog.write(message) }
    )

    @discardableResult
    static func save(_ value: String, for account: String) -> Bool {
        keychain.save(value, account: account)
    }

    static func read(_ account: String) -> String? {
        let current = keychain.read(account: account)
        if let current, !current.isEmpty {
            return current
        }
        guard let legacy = legacyKeychain.read(account: account), !legacy.isEmpty else {
            return current
        }
        // Chuyển key cũ sang service mới (best-effort); đọc được thì vẫn trả key dù ghi lỗi.
        if keychain.save(legacy, account: account) {
            _ = legacyKeychain.delete(account: account)
            DebugLog.write("[keychain] migrated legacy key account=\(account)")
        }
        return legacy
    }

    /// Idempotent: xoá key không tồn tại vẫn là thành công.
    @discardableResult
    static func delete(_ account: String) -> Bool {
        let deleted = keychain.delete(account: account)
        let legacyDeleted = legacyKeychain.delete(account: account)
        return deleted && legacyDeleted
    }

    /// Đọc mọi account cần API key để kích hoạt việc chuyển key cũ ở `read`.
    static func migrateLegacyKeys() {
        for kind in EngineKind.allCases where kind.requiresAPIKey {
            _ = read(account(for: kind))
        }
    }

    static func hasKey(_ kind: EngineKind) -> Bool {
        !(read(account(for: kind)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func account(for kind: EngineKind) -> String {
        "api-key-\(kind.rawValue)"
    }
}
