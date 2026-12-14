import Foundation
import Security

/// Một item Keychain kèm mức bảo vệ đang lưu.
public struct AppzKeychainItem: Equatable, Sendable {
    public var data: Data
    public var accessibility: String

    public init(data: Data, accessibility: String) {
        self.data = data
        self.accessibility = accessibility
    }
}

/// Nơi lưu item Keychain; tách protocol để test không cần chạm Keychain thật.
public protocol AppzKeychainBackend: Sendable {
    func get(service: String, account: String) -> AppzKeychainItem?
    func set(service: String, account: String, data: Data, accessibility: String) -> Bool
    func delete(service: String, account: String) -> Bool
}

/// Backend Keychain thật; các hàm SecItem có thể inject để test.
public final class SystemKeychainBackend: AppzKeychainBackend, @unchecked Sendable {
    public typealias SecCopyMatchingFn = @Sendable (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus
    public typealias SecUpdateFn = @Sendable (CFDictionary, CFDictionary) -> OSStatus
    public typealias SecAddFn = @Sendable (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus
    public typealias SecDeleteFn = @Sendable (CFDictionary) -> OSStatus
    public typealias LogHandler = @Sendable (String) -> Void

    private let copyMatchingFn: SecCopyMatchingFn
    private let updateFn: SecUpdateFn
    private let addFn: SecAddFn
    private let deleteFn: SecDeleteFn
    private let log: LogHandler?

    public init(
        copyMatching: @escaping SecCopyMatchingFn = { SecItemCopyMatching($0, $1) },
        update: @escaping SecUpdateFn = { SecItemUpdate($0, $1) },
        add: @escaping SecAddFn = { SecItemAdd($0, $1) },
        delete: @escaping SecDeleteFn = { SecItemDelete($0) },
        log: LogHandler? = nil
    ) {
        copyMatchingFn = copyMatching
        updateFn = update
        addFn = add
        deleteFn = delete
        self.log = log
    }

    public func get(service: String, account: String) -> AppzKeychainItem? {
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
              let dictionary = result as? [String: Any],
              let data = dictionary[kSecValueData as String] as? Data
        else {
            if status != errSecSuccess, status != errSecItemNotFound {
                log?("keychain read failed account=\(account) status=\(status)")
            }
            return nil
        }
        let accessibility = (dictionary[kSecAttrAccessible as String] as? String)
            ?? AppzKeychain.afterFirstUnlockThisDeviceOnly
        return AppzKeychainItem(data: data, accessibility: accessibility)
    }

    public func set(service: String, account: String, data: Data, accessibility: String) -> Bool {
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
            log?("keychain save failed account=\(account) status=\(updateStatus)")
            return false
        }
        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = accessibility
        let addStatus = addFn(addQuery as CFDictionary, nil)
        if addStatus != errSecSuccess {
            log?("keychain save failed account=\(account) status=\(addStatus)")
        }
        return addStatus == errSecSuccess
    }

    public func delete(service: String, account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = deleteFn(query as CFDictionary)
        if status != errSecSuccess, status != errSecItemNotFound {
            log?("keychain delete failed account=\(account) status=\(status)")
        }
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

/// Backend giữ item trong RAM, dùng cho test thay vì Keychain thật.
public final class VolatileKeychainBackend: AppzKeychainBackend, @unchecked Sendable {
    public static let shared = VolatileKeychainBackend()

    private let lock = NSLock()
    private var storage: [String: AppzKeychainItem] = [:]

    public init() {}

    private func key(service: String, account: String) -> String {
        "\(service)|\(account)"
    }

    public func get(service: String, account: String) -> AppzKeychainItem? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key(service: service, account: account)]
    }

    public func set(service: String, account: String, data: Data, accessibility: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        storage[key(service: service, account: account)] = AppzKeychainItem(data: data, accessibility: accessibility)
        return true
    }

    public func delete(service: String, account: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: key(service: service, account: account))
        return true
    }
}

/// Facade Keychain dùng chung: service cố định, mỗi item là một account.
public struct AppzKeychain: Sendable {
    public typealias LogHandler = @Sendable (String) -> Void

    /// Chỉ đọc khi máy đã mở khoá, không theo backup sang máy khác.
    public static let whenUnlockedThisDeviceOnly = kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
    /// Đọc được sau lần mở khoá đầu tiên, không theo backup sang máy khác.
    public static let afterFirstUnlockThisDeviceOnly = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String

    public let service: String
    private let backend: any AppzKeychainBackend
    private let log: LogHandler?

    public init(service: String, backend: (any AppzKeychainBackend)? = nil, log: LogHandler? = nil) {
        self.service = service
        self.backend = backend ?? SystemKeychainBackend(log: log)
        self.log = log
    }

    /// Đọc chuỗi; nếu item đang ở mức bảo vệ khác `migratingTo` thì ghi lại với mức mới.
    public func read(account: String, migratingTo accessibility: String? = nil) -> String? {
        guard let item = backend.get(service: service, account: account) else { return nil }
        if let accessibility, item.accessibility != accessibility {
            let migrated = backend.set(service: service, account: account, data: item.data, accessibility: accessibility)
            if !migrated {
                log?("keychain accessibility migration failed account=\(account) target=\(accessibility)")
            }
        }
        return String(data: item.data, encoding: .utf8)
    }

    @discardableResult
    public func save(
        _ value: String,
        account: String,
        accessibility: String = AppzKeychain.whenUnlockedThisDeviceOnly
    ) -> Bool {
        save(Data(value.utf8), account: account, accessibility: accessibility)
    }

    @discardableResult
    public func save(
        _ data: Data,
        account: String,
        accessibility: String = AppzKeychain.whenUnlockedThisDeviceOnly
    ) -> Bool {
        let saved = backend.set(service: service, account: account, data: data, accessibility: accessibility)
        if !saved {
            log?("keychain save failed account=\(account)")
        }
        return saved
    }

    /// Idempotent: xoá account không tồn tại vẫn là thành công.
    @discardableResult
    public func delete(account: String) -> Bool {
        let deleted = backend.delete(service: service, account: account)
        if !deleted {
            log?("keychain delete failed account=\(account)")
        }
        return deleted
    }
}
