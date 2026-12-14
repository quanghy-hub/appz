import AppzFoundation
import Foundation

/// Token GitHub cho updater, lưu trong Keychain của app hiện tại.
/// Lưu ý: Keychain items bị giới hạn bởi ACL theo signing identity của app, nên token đã lưu
/// trong một app không tự động đọc được từ app khác trong cùng hệ Appz — mỗi app cần token riêng
/// (hoặc app ký bằng cùng identity mới chia sẻ được).
enum HubTokenStore {
    private static let keychain = AppzKeychain(service: "com.appz.hub")
    private static let account = "github-token"

    static func read() -> String? {
        keychain.read(account: account)
    }

    /// Lưu token mới; chuỗi rỗng nghĩa là xoá token. Trả false nếu Keychain từ chối.
    @discardableResult
    static func save(_ token: String) -> Bool {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return keychain.delete(account: account)
        }
        return keychain.save(trimmed, account: account)
    }

    static func delete() {
        keychain.delete(account: account)
    }
}
