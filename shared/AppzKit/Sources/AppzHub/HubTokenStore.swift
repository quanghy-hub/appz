import AppzFoundation
import Foundation

/// Token GitHub dùng chung cho updater, lưu trong Keychain của app hiện tại.
public enum HubTokenStore {
    private static let keychain = AppzKeychain(service: "com.appz.hub")
    private static let account = "github-token"

    public static func read() -> String? {
        keychain.read(account: account)
    }

    /// Lưu token mới; chuỗi rỗng nghĩa là xoá token. Trả false nếu Keychain từ chối.
    @discardableResult
    public static func save(_ token: String) -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return keychain.delete(account: account)
        }
        return keychain.save(trimmed, account: account)
    }

    public static func delete() {
        keychain.delete(account: account)
    }
}
