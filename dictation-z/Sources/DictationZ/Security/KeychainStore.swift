import Foundation
import Security

/// API key lưu trong Keychain, không bao giờ vào UserDefaults hay file log.
///
/// Lỗi Keychain là lỗi thật: mọi OSStatus (trừ `errSecItemNotFound`, coi là "chưa có key")
/// đều được ghi vào `DebugLog` để không âm thầm tắt engine. Giá trị key không bao giờ được log.
enum KeychainStore {
    private static let service = "com.best.dictationz"

    @discardableResult
    static func save(_ value: String, for account: String) -> Bool {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        // Chỉ đọc được khi máy đã mở khoá và không theo backup sang máy khác.
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            insert.merge(attributes) { _, new in new }
            let addStatus = SecItemAdd(insert as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                logFailure("save", account: account, status: addStatus)
                return false
            }
            return true
        }
        guard status == errSecSuccess else {
            logFailure("save", account: account, status: status)
            return false
        }
        return true
    }

    static func read(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        // Chưa lưu key lần nào: đây là "không có", không phải lỗi.
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            logFailure("read", account: account, status: status)
            return nil
        }
        guard let data = item as? Data else {
            DebugLog.write("keychain read failed account=\(account) status=\(status) reason=unexpected-item")
            return nil
        }
        guard let value = String(data: data, encoding: .utf8) else {
            DebugLog.write("keychain read failed account=\(account) status=\(status) reason=not-utf8")
            return nil
        }
        return value
    }

    /// Idempotent: xoá key không tồn tại vẫn là thành công.
    @discardableResult
    static func delete(_ account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status == errSecItemNotFound {
            return true
        }
        guard status == errSecSuccess else {
            logFailure("delete", account: account, status: status)
            return false
        }
        return true
    }

    static func hasKey(_ kind: EngineKind) -> Bool {
        !(read(account(for: kind)) ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    static func account(for kind: EngineKind) -> String {
        "api-key-\(kind.rawValue)"
    }

    /// Chỉ log tên account và OSStatus; giá trị key tuyệt đối không vào log.
    private static func logFailure(_ operation: String, account: String, status: OSStatus) {
        DebugLog.write("keychain \(operation) failed account=\(account) status=\(status)")
    }
}
