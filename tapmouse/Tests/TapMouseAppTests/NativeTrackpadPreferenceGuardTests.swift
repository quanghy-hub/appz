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

        // Poll the fake backend until the async sync has written the disabled value.
        let synced = waitUntil {
            fakeBackend.read(
                domain: "com.apple.AppleMultitouchTrackpad",
                key: "TrackpadThreeFingerTapGesture",
                currentHost: false
            ) == "0"
        }
        XCTAssertTrue(synced, "sync() must write disabled value within timeout")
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

        // Poll the fake backend until the async sync has written the disabled value.
        let synced = waitUntil {
            fakeBackend.read(
                domain: "com.apple.AppleMultitouchTrackpad",
                key: "TrackpadThreeFingerTapGesture",
                currentHost: false
            ) == "0"
        }
        XCTAssertTrue(synced, "sync() must write disabled value within timeout")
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

    func testFourFingerTapDoesNotTouchNativePreferences() {
        guard let suiteName = Optional("test-\(UUID().uuidString)"),
              let testDefaults = UserDefaults(suiteName: suiteName)
        else {
            XCTFail("Failed to create isolated UserDefaults")
            return
        }
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        guard let group = NativeTrackpadPreferenceGuard.preferenceGroups.first(where: { $0.name == "Three/Four Finger Tap" }) else {
            XCTFail("Three/Four Finger Tap preference group not found")
            return
        }

        let fakeBackend = FakePreferenceBackend()
        let guardInstance = NativeTrackpadPreferenceGuard(backend: fakeBackend, userDefaults: testDefaults)

        let fourFingerTap = TrackpadGestureID(fingerCount: .four, kind: .tap)
        var settings = TrackpadSettings.default
        let fourFingerMapping = TrackpadGestureMapping(
            gesture: fourFingerTap,
            enabled: true,
            action: .catalogAction(actionId: "spotlight")
        )
        settings.mappings = [fourFingerMapping]

        guardInstance.sync(with: settings)

        // Drain the serial preferenceQueue by submitting a synchronous restoreAll (no-op when
        // nothing was written) and waiting for it to return.  After restoreAll() returns the
        // earlier async sync() work is guaranteed to have completed.
        guardInstance.restoreAll()

        // 4-finger tap has no native default, so none of the managed keys should be written
        for write in group.writes {
            let writtenValue = fakeBackend.read(domain: write.domain, key: write.key, currentHost: write.currentHost)
            XCTAssertNil(
                writtenValue,
                "4-finger tap mapping should not write \(write.key) in \(write.domain) because it has no native default"
            )
        }

        // 3-finger tap HAS a native default (Look Up), so it DOES disable its keys
        let threeFingerTap = TrackpadGestureID(fingerCount: .three, kind: .tap)
        let threeFingerMapping = TrackpadGestureMapping(
            gesture: threeFingerTap,
            enabled: true,
            action: .catalogAction(actionId: "spotlight")
        )
        settings.mappings = [threeFingerMapping]

        guardInstance.sync(with: settings)

        // Poll until the async sync has disabled all the group's managed keys.
        let allDisabled = waitUntil {
            group.writes.allSatisfy { write in
                fakeBackend.read(domain: write.domain, key: write.key, currentHost: write.currentHost)
                    == write.disabledValue
            }
        }
        XCTAssertTrue(allDisabled, "3-finger sync must disable all group writes within timeout")

        for write in group.writes {
            let writtenValue = fakeBackend.read(domain: write.domain, key: write.key, currentHost: write.currentHost)
            XCTAssertEqual(
                writtenValue,
                write.disabledValue,
                "3-finger tap mapping should disable \(write.key) to \(write.disabledValue) in \(write.domain)"
            )
        }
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
