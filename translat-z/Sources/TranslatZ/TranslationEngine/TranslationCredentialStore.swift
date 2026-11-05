import Foundation
import Security

struct SecretBackendItem: Equatable, Sendable {
    var data: Data
    var accessibility: String
}

protocol SecretBackend: Sendable {
    func get(service: String, account: String) -> SecretBackendItem?
    func set(service: String, account: String, data: Data, accessibility: String) -> Bool
    func delete(service: String, account: String) -> Bool
}

final class KeychainSecretBackend: SecretBackend, @unchecked Sendable {
    typealias SecCopyMatchingFn = @Sendable (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus
    typealias SecUpdateFn = @Sendable (CFDictionary, CFDictionary) -> OSStatus
    typealias SecAddFn = @Sendable (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus
    typealias SecDeleteFn = @Sendable (CFDictionary) -> OSStatus

    private let copyMatchingFn: SecCopyMatchingFn
    private let updateFn: SecUpdateFn
    private let addFn: SecAddFn
    private let deleteFn: SecDeleteFn

    init(
        copyMatching: @escaping SecCopyMatchingFn = { SecItemCopyMatching($0, $1) },
        update: @escaping SecUpdateFn = { SecItemUpdate($0, $1) },
        add: @escaping SecAddFn = { SecItemAdd($0, $1) },
        delete: @escaping SecDeleteFn = { SecItemDelete($0) }
    ) {
        copyMatchingFn = copyMatching
        updateFn = update
        addFn = add
        deleteFn = delete
    }

    func get(service: String, account: String) -> SecretBackendItem? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: CFTypeRef?
        let status = copyMatchingFn(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let dict = result as? [String: Any],
              let data = dict[kSecValueData as String] as? Data
        else {
            return nil
        }

        let accessibility = (dict[kSecAttrAccessible as String] as? String)
            ?? (kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        return SecretBackendItem(data: data, accessibility: accessibility)
    }

    func set(service: String, account: String, data: Data, accessibility: String) -> Bool {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: accessibility
        ]

        let updateStatus = updateFn(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return true
        }

        guard updateStatus == errSecItemNotFound else {
            return false
        }

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = accessibility
        return addFn(addQuery as CFDictionary, nil) == errSecSuccess
    }

    func delete(service: String, account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = deleteFn(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

public struct TranslationCredentialStore: Sendable {
    public enum Account: String, Sendable {
        case youdaoAppId
        case youdaoAppKey
    }

    public static let shared = TranslationCredentialStore()

    private let service: String
    private let backend: SecretBackend

    init(
        service: String = "com.best.translatz.translation-credentials",
        backend: SecretBackend = KeychainSecretBackend()
    ) {
        self.service = service
        self.backend = backend
    }

    public func string(for account: Account) -> String? {
        guard let item = backend.get(service: service, account: account.rawValue),
              let value = String(data: item.data, encoding: .utf8)
        else {
            return nil
        }

        let targetAccessibility = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        if item.accessibility != targetAccessibility {
            _ = backend.set(
                service: service,
                account: account.rawValue,
                data: item.data,
                accessibility: targetAccessibility
            )
        }

        return value
    }

    @discardableResult
    public func set(_ value: String, for account: Account) -> Bool {
        guard !value.isEmpty else {
            return delete(account)
        }

        let data = Data(value.utf8)
        let targetAccessibility = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        return backend.set(
            service: service,
            account: account.rawValue,
            data: data,
            accessibility: targetAccessibility
        )
    }

    @discardableResult
    public func delete(_ account: Account) -> Bool {
        backend.delete(service: service, account: account.rawValue)
    }
}
