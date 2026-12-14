@testable import AppzFoundation
import Foundation
import Testing

@Suite("AppzKeychain")
struct AppzKeychainTests {
    @Test
    func savesReadsAndDeletes() {
        let backend = VolatileKeychainBackend()
        let keychain = AppzKeychain(service: "test.service", backend: backend)
        #expect(keychain.read(account: "token") == nil)

        #expect(keychain.save("secret-value", account: "token"))
        #expect(keychain.read(account: "token") == "secret-value")
        #expect(backend.get(service: "test.service", account: "token")?.accessibility == AppzKeychain.whenUnlockedThisDeviceOnly)

        #expect(keychain.delete(account: "token"))
        #expect(keychain.read(account: "token") == nil)
        // Xoá lần nữa vẫn thành công (idempotent).
        #expect(keychain.delete(account: "token"))
    }

    @Test
    func readMigratesAccessibilityWhenRequested() {
        let backend = VolatileKeychainBackend()
        _ = backend.set(service: "test.service", account: "token", data: Data("v".utf8), accessibility: "old")

        let keychain = AppzKeychain(service: "test.service", backend: backend)
        let value = keychain.read(account: "token", migratingTo: AppzKeychain.afterFirstUnlockThisDeviceOnly)

        #expect(value == "v")
        #expect(backend.get(service: "test.service", account: "token")?.accessibility
            == AppzKeychain.afterFirstUnlockThisDeviceOnly)
    }

    @Test
    func logsFailuresWithoutTheSecret() {
        final class FailingBackend: AppzKeychainBackend, @unchecked Sendable {
            func get(service _: String, account _: String) -> AppzKeychainItem? {
                nil
            }

            func set(service _: String, account _: String, data _: Data, accessibility _: String) -> Bool {
                false
            }

            func delete(service _: String, account _: String) -> Bool {
                false
            }
        }
        final class LogBox: @unchecked Sendable {
            private let lock = NSLock()
            private var messages: [String] = []

            func append(_ message: String) {
                lock.lock()
                defer { lock.unlock() }
                messages.append(message)
            }

            var all: [String] {
                lock.lock()
                defer { lock.unlock() }
                return messages
            }
        }
        let box = LogBox()
        let keychain = AppzKeychain(
            service: "test.service",
            backend: FailingBackend(),
            log: { message in box.append(message) }
        )

        #expect(!keychain.save("super-secret", account: "token"))
        #expect(!keychain.delete(account: "token"))
        let logged = box.all
        #expect(logged.count == 2)
        #expect(logged.allSatisfy { !$0.contains("super-secret") })
    }
}
