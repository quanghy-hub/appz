import AppzKitTestSupport
@testable import AppzTranslation
import Foundation
import Security
import XCTest

final class CredentialStoreTests: XCTestCase {
    private let testService = "com.best.translatz.test-credentials"
    private var backend: InMemorySecretBackend!
    private var store: TranslationCredentialStore!

    override func setUp() {
        super.setUp()
        backend = InMemorySecretBackend()
        store = TranslationCredentialStore(service: testService, backend: backend)
    }

    override func tearDown() {
        backend = nil
        store = nil
        super.tearDown()
    }

    func testNewWriteUsesAfterFirstUnlockThisDeviceOnly() {
        let success = store.set("test_id_123", for: .youdaoAppId)
        XCTAssertTrue(success)

        let item = backend.get(service: testService, account: TranslationCredentialStore.Account.youdaoAppId.rawValue)
        XCTAssertNotNil(item)
        XCTAssertEqual(item?.accessibility, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        XCTAssertEqual(store.string(for: .youdaoAppId), "test_id_123")
    }

    func testReadMigratesOldAccessibilityToNew() {
        let oldAccessibility = kSecAttrAccessibleAfterFirstUnlock as String
        let newAccessibility = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String

        backend.seed(
            service: testService,
            account: TranslationCredentialStore.Account.youdaoAppKey.rawValue,
            value: "legacy_secret_key",
            accessibility: oldAccessibility
        )

        XCTAssertEqual(backend.writeCount, 0)
        let itemBefore = backend.get(service: testService, account: TranslationCredentialStore.Account.youdaoAppKey.rawValue)
        XCTAssertEqual(itemBefore?.accessibility, oldAccessibility)

        let value = store.string(for: .youdaoAppKey)
        XCTAssertEqual(value, "legacy_secret_key")

        // Migration rewrite occurred
        XCTAssertEqual(backend.writeCount, 1)
        let itemAfter = backend.get(service: testService, account: TranslationCredentialStore.Account.youdaoAppKey.rawValue)
        XCTAssertEqual(itemAfter?.accessibility, newAccessibility)

        // Second read does not trigger another write
        let valueSecondRead = store.string(for: .youdaoAppKey)
        XCTAssertEqual(valueSecondRead, "legacy_secret_key")
        XCTAssertEqual(backend.writeCount, 1)
    }

    func testEmptyValueDeletesCredential() {
        store.set("some_value", for: .youdaoAppId)
        XCTAssertEqual(store.string(for: .youdaoAppId), "some_value")

        let deleted = store.set("", for: .youdaoAppId)
        XCTAssertTrue(deleted)
        XCTAssertNil(store.string(for: .youdaoAppId))
        XCTAssertNil(backend.get(service: testService, account: TranslationCredentialStore.Account.youdaoAppId.rawValue))
    }

    func testExplicitDeleteCredential() {
        store.set("some_value", for: .youdaoAppId)
        XCTAssertEqual(store.string(for: .youdaoAppId), "some_value")

        let deleted = store.delete(.youdaoAppId)
        XCTAssertTrue(deleted)
        XCTAssertNil(store.string(for: .youdaoAppId))
    }

    func testNonExistentAccountReturnsNil() {
        XCTAssertNil(store.string(for: .youdaoAppId))
    }

    func testKeychainSecretBackendGetFound() {
        let box = FlagBox()
        box.dict = [
            kSecValueData as String: Data("test_token".utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        ]

        let backend = KeychainSecretBackend(
            copyMatching: { _, resultPtr in
                if let dict = box.dict {
                    resultPtr?.pointee = dict as CFDictionary
                }
                return errSecSuccess
            }
        )

        let item = backend.get(service: "svc", account: "acc")
        XCTAssertNotNil(item)
        XCTAssertEqual(item?.accessibility, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        XCTAssertEqual(item?.data, Data("test_token".utf8))
    }

    func testKeychainSecretBackendGetNotFound() {
        let backend = KeychainSecretBackend(
            copyMatching: { _, _ in
                errSecItemNotFound
            }
        )

        let item = backend.get(service: "svc", account: "acc")
        XCTAssertNil(item)
    }

    func testKeychainSecretBackendSetUpdateSuccess() {
        let box = FlagBox()
        let backend = KeychainSecretBackend(
            update: { _, _ in
                box.flag = true
                return errSecSuccess
            }
        )

        let success = backend.set(service: "svc", account: "acc", data: Data("abc".utf8), accessibility: "cku")
        XCTAssertTrue(success)
        XCTAssertTrue(box.flag)
    }

    func testKeychainSecretBackendSetUpdateNotFoundThenAddSuccess() {
        let box = FlagBox()
        let backend = KeychainSecretBackend(
            update: { _, _ in
                errSecItemNotFound
            },
            add: { _, _ in
                box.flag = true
                return errSecSuccess
            }
        )

        let success = backend.set(service: "svc", account: "acc", data: Data("abc".utf8), accessibility: "cku")
        XCTAssertTrue(success)
        XCTAssertTrue(box.flag)
    }

    func testKeychainSecretBackendSetUpdateFailsOtherError() {
        let backend = KeychainSecretBackend(
            update: { _, _ in
                errSecAuthFailed
            }
        )

        let success = backend.set(service: "svc", account: "acc", data: Data("abc".utf8), accessibility: "cku")
        XCTAssertFalse(success)
    }

    func testKeychainSecretBackendDelete() {
        let box = FlagBox()
        let backend = KeychainSecretBackend(
            delete: { _ in
                box.flag = true
                return errSecSuccess
            }
        )

        let success = backend.delete(service: "svc", account: "acc")
        XCTAssertTrue(success)
        XCTAssertTrue(box.flag)
    }
}

private final class FlagBox: @unchecked Sendable {
    var flag = false
    var dict: [String: Any]?
}
