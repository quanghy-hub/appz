import AppzTranslation
import Foundation

/// Shared in-memory `SecretBackend` for tests (formerly duplicated in AppzKit and TextZ tests).
public final class InMemorySecretBackend: SecretBackend, @unchecked Sendable {
    private let lock = NSLock()
    public private(set) var storage: [String: SecretBackendItem] = [:]
    public private(set) var writeCount = 0
    public private(set) var deleteCount = 0

    public init() {}

    private func key(service: String, account: String) -> String {
        "\(service)/\(account)"
    }

    public func get(service: String, account: String) -> SecretBackendItem? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key(service: service, account: account)]
    }

    public func set(service: String, account: String, data: Data, accessibility: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        writeCount += 1
        storage[key(service: service, account: account)] = SecretBackendItem(data: data, accessibility: accessibility)
        return true
    }

    public func delete(service: String, account: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        deleteCount += 1
        storage.removeValue(forKey: key(service: service, account: account))
        return true
    }

    public func seed(service: String, account: String, value: String, accessibility: String) {
        lock.lock()
        defer { lock.unlock() }
        storage[key(service: service, account: account)] = SecretBackendItem(
            data: Data(value.utf8),
            accessibility: accessibility
        )
    }
}
