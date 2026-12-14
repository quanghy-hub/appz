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
        // NOTE: keep this exact service string. Renaming it would orphan every credential
        // already stored in users' keychains (items are keyed by service + account).
        service: String = "com.best.translatz.translation-credentials",
        backend: (any AppzKeychainBackend)? = nil
    ) {
        self.service = service
        self.backend = backend ?? Self.defaultBackend()
    }

    private static func defaultBackend() -> SecretBackend {
        AppInstanceGuard.isRunningTests ? VolatileSecretBackend.shared : KeychainSecretBackend()
    }

    /// Facade over the shared keychain; `backend` stays injectable for tests.
    private var keychain: AppzKeychain {
        AppzKeychain(service: service, backend: backend)
    }

    public func string(for account: Account) -> String? {
        keychain.read(
            account: account.rawValue,
            migratingTo: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        )
    }

    @discardableResult
    public func set(_ value: String, for account: Account) -> Bool {
        guard !value.isEmpty else {
            return delete(account)
        }

        return keychain.save(
            value,
            account: account.rawValue,
            accessibility: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        )
    }

    @discardableResult
    public func delete(_ account: Account) -> Bool {
        keychain.delete(account: account.rawValue)
    }
}
