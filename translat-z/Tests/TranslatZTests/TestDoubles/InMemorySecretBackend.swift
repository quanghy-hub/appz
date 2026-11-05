import Foundation
import Security
@testable import TranslatZ

final class InMemorySecretBackend: SecretBackend, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var storage: [String: SecretBackendItem] = [:]
    private(set) var writeCount = 0
    private(set) var deleteCount = 0

    init() {}

    private func key(service: String, account: String) -> String {
        "\(service)/\(account)"
    }

    func get(service: String, account: String) -> SecretBackendItem? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key(service: service, account: account)]
    }

    func set(service: String, account: String, data: Data, accessibility: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        writeCount += 1
        storage[key(service: service, account: account)] = SecretBackendItem(data: data, accessibility: accessibility)
        return true
    }

    func delete(service: String, account: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        deleteCount += 1
        storage.removeValue(forKey: key(service: service, account: account))
        return true
    }

    func seed(service: String, account: String, value: String, accessibility: String) {
        lock.lock()
        defer { lock.unlock() }
        storage[key(service: service, account: account)] = SecretBackendItem(
            data: Data(value.utf8),
            accessibility: accessibility
        )
    }
}
