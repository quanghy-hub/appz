import AppzFoundation
import Foundation
import Security

// Backend Keychain dùng chung từ AppzFoundation; giữ typealias để code và test cũ không phải đổi.
public typealias SecretBackendItem = AppzKeychainItem
public typealias SecretBackend = AppzKeychainBackend
typealias KeychainSecretBackend = SystemKeychainBackend
typealias VolatileSecretBackend = VolatileKeychainBackend

public struct TranslationCredentialStore: Sendable {
    public enum Account: String, Sendable {
        case youdaoAppId
        case youdaoAppKey
    }

    public static let shared = TranslationCredentialStore()

    private let service: String
    private let backend: SecretBackend

    public init(
        service: String = "com.best.translatz.translation-credentials",
        backend: (any AppzKeychainBackend)? = nil
    ) {
        self.service = service
        self.backend = backend ?? Self.defaultBackend()
    }

    private static func defaultBackend() -> SecretBackend {
        AppInstanceGuard.isRunningTests ? VolatileSecretBackend.shared : KeychainSecretBackend()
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
