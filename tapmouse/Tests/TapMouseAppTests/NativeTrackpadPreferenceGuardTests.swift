import Foundation
import TapMouseCore
import XCTest

final class FakePreferenceBackend: PreferenceBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var store: [String: String] = [:]

    private func storageKey(domain: String, key: String, currentHost: Bool) -> String {
        "\(domain):\(key):\(currentHost)"
    }

    func read(domain: String, key: String, currentHost: Bool) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return store[storageKey(domain: domain, key: key, currentHost: currentHost)]
    }

    func write(
        domain: String,
        key: String,
        value: String,
        valueType _: PreferenceValueType,
        currentHost: Bool
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        store[storageKey(domain: domain, key: key, currentHost: currentHost)] = value
        return true
    }

    func delete(domain: String, key: String, currentHost: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        store.removeValue(forKey: storageKey(domain: domain, key: key, currentHost: currentHost))
        return true
    }

    func contains(domain: String, key: String, currentHost: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return store[storageKey(domain: domain, key: key, currentHost: currentHost)] != nil
    }
}

final class NativeTrackpadPreferenceGuardTests: XCTestCase {
    func testLookUpGroupRestoredFallbackValueIsTwo() {
        guard let lookUpGroup = NativeTrackpadPreferenceGuard.preferenceGroups.first(where: { $0.name == "Look Up" }) else {
            XCTFail("Look Up group not found")
            return
        }
        let threeFingerWrites = lookUpGroup.writes.filter { $0.key == "TrackpadThreeFingerTapGesture" }
        XCTAssertFalse(threeFingerWrites.isEmpty, "TrackpadThreeFingerTapGesture writes must exist")
        for write in threeFingerWrites {
            XCTAssertEqual(
                write.restoredFallbackValue,
                "2",
                "Look Up group restoredFallbackValue for TrackpadThreeFingerTapGesture must be 2 (macOS default, Look Up enabled)"
            )
        }
    }

    func testRestoreDeletesKeyWhenKeyDidNotExistBeforeTapMouseChangedIt() {
        guard let suiteName = Optional("test-\(UUID().uuidString)"),
              let testDefaults = UserDefaults(suiteName: suiteName)
        else {
            XCTFail("Failed to create isolated UserDefaults")
            return
        }
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let fakeBackend = FakePreferenceBackend()
        let guardInstance = NativeTrackpadPreferenceGuard(backend: fakeBackend, userDefaults: testDefaults)

        let gesture = TrackpadGestureID(fingerCount: .three, kind: .tap)
        var settings = TrackpadSettings.default
        let mapping = TrackpadGestureMapping(
            gesture: gesture,
            enabled: true,
            action: .catalogAction(actionId: "spotlight")
        )
        settings.mappings = [mapping]

        // Ensure key did not exist initially
        XCTAssertNil(
            fakeBackend.read(domain: "com.apple.AppleMultitouchTrackpad", key: "TrackpadThreeFingerTapGesture", currentHost: false)
        )

        // 1. Sync settings -> disables native default
        guardInstance.sync(with: settings)

        // Give preferenceQueue a moment to complete async sync
        let exp = expectation(description: "sync applied")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) {
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)

        XCTAssertEqual(
            fakeBackend.read(domain: "com.apple.AppleMultitouchTrackpad", key: "TrackpadThreeFingerTapGesture", currentHost: false),
            "0"
        )

        // 2. Restore all preferences
        guardInstance.restoreAll()

        // 3. Since key did not exist before TapMouse changed it, restore must DELETE the key, not write fallback value!
        let valueAfterRestore = fakeBackend.read(
            domain: "com.apple.AppleMultitouchTrackpad",
            key: "TrackpadThreeFingerTapGesture",
            currentHost: false
        )
        XCTAssertNil(
            valueAfterRestore,
            "Key did not exist before TapMouse changed it; restore must DELETE the key, but found \(String(describing: valueAfterRestore))"
        )
    }

    func testBackupApplyRestoreRoundTripWhenKeyExisted() {
        guard let suiteName = Optional("test-\(UUID().uuidString)"),
              let testDefaults = UserDefaults(suiteName: suiteName)
        else {
            XCTFail("Failed to create isolated UserDefaults")
            return
        }
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let fakeBackend = FakePreferenceBackend()
        let guardInstance = NativeTrackpadPreferenceGuard(backend: fakeBackend, userDefaults: testDefaults)

        _ = fakeBackend.write(
            domain: "com.apple.AppleMultitouchTrackpad",
            key: "TrackpadThreeFingerTapGesture",
            value: "2",
            valueType: .int,
            currentHost: false
        )

        let gesture = TrackpadGestureID(fingerCount: .three, kind: .tap)
        var settings = TrackpadSettings.default
        let mapping = TrackpadGestureMapping(
            gesture: gesture,
            enabled: true,
            action: .catalogAction(actionId: "spotlight")
        )
        settings.mappings = [mapping]

        guardInstance.sync(with: settings)

        let exp = expectation(description: "sync applied")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) {
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)

        XCTAssertEqual(
            fakeBackend.read(domain: "com.apple.AppleMultitouchTrackpad", key: "TrackpadThreeFingerTapGesture", currentHost: false),
            "0"
        )

        guardInstance.restoreAll()

        XCTAssertEqual(
            fakeBackend.read(domain: "com.apple.AppleMultitouchTrackpad", key: "TrackpadThreeFingerTapGesture", currentHost: false),
            "2"
        )
    }

    func testFourFingerTapDisablesNativePreferences() {
        guard let suiteName = Optional("test-\(UUID().uuidString)"),
              let testDefaults = UserDefaults(suiteName: suiteName)
        else {
            XCTFail("Failed to create isolated UserDefaults")
            return
        }
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let fakeBackend = FakePreferenceBackend()
        let guardInstance = NativeTrackpadPreferenceGuard(backend: fakeBackend, userDefaults: testDefaults)

        let fourFingerTap = TrackpadGestureID(fingerCount: .four, kind: .tap)
        var settings = TrackpadSettings.default
        let mapping = TrackpadGestureMapping(
            gesture: fourFingerTap,
            enabled: true,
            action: .catalogAction(actionId: "spotlight")
        )
        settings.mappings = [mapping]

        guardInstance.sync(with: settings)

        let exp = expectation(description: "sync applied")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) {
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)

        XCTAssertEqual(
            fakeBackend.read(domain: "com.apple.AppleMultitouchTrackpad", key: "ActuateDetents", currentHost: false),
            "false",
            "4-finger tap mapping should disable ActuateDetents in native preference guard"
        )
    }

    func testRestoreAllWithZeroTimeoutDoesNotBlock() {
        guard let suiteName = Optional("test-\(UUID().uuidString)"),
              let testDefaults = UserDefaults(suiteName: suiteName)
        else {
            XCTFail("Failed to create isolated UserDefaults")
            return
        }
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let fakeBackend = FakePreferenceBackend()
        let guardInstance = NativeTrackpadPreferenceGuard(backend: fakeBackend, userDefaults: testDefaults)

        let start = Date()
        guardInstance.restoreAll(timeout: 0.0)
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertTrue(elapsed < 0.1, "Non-waiting restoreAll should return immediately, took \(elapsed)s")
    }
}
