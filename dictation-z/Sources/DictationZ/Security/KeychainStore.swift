import AppzFoundation
import Foundation

/// API key lưu trong Keychain, không bao giờ vào UserDefaults hay file log.
///
/// Lỗi Keychain là lỗi thật: mọi OSStatus (trừ `errSecItemNotFound`, coi là "chưa có key")
/// đều được ghi vào `DebugLog` để không âm thầm tắt engine. Giá trị key không bao giờ được log.
enum KeychainStore {
    private static let keychain = AppzKeychain(
        service: "com.best.dictationz",
        log: { message in DebugLog.write(message) }
    )

    @discardableResult
    static func save(_ value: String, for account: String) -> Bool {
        keychain.save(value, account: account)
    }

    static func read(_ account: String) -> String? {
        keychain.read(account: account)
    }

    /// Idempotent: xoá key không tồn tại vẫn là thành công.
    @discardableResult
    static func delete(_ account: String) -> Bool {
        keychain.delete(account: account)
    }

    static func hasKey(_ kind: EngineKind) -> Bool {
        !(read(account(for: kind)) ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    static func account(for kind: EngineKind) -> String {
        "api-key-\(kind.rawValue)"
    }
}
