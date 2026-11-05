import Foundation
import Testing

// MARK: - Fake AutoLaunchManaging

final class FakeAutoLaunchManager: AutoLaunchManaging, @unchecked Sendable {
    var stubbedEnabled: Bool
    var shouldThrow: Bool
    var setEnabledCallCount = 0
    var lastSetValue: Bool?

    struct FakeError: LocalizedError {
        var errorDescription: String? {
            "Fake launch error"
        }
    }

    init(stubbedEnabled: Bool = false, shouldThrow: Bool = false) {
        self.stubbedEnabled = stubbedEnabled
        self.shouldThrow = shouldThrow
    }

    var isEnabled: Bool {
        stubbedEnabled
    }

    func setEnabled(_ enabled: Bool) throws {
        setEnabledCallCount += 1
        lastSetValue = enabled
        if shouldThrow {
            throw FakeError()
        }
        stubbedEnabled = enabled
    }
}

// MARK: - Tests (J2f: nested in DefaultsBackedSuites for .serialized execution)

extension DefaultsBackedSuites {
    @Suite("SettingsViewModel Tests")
    @MainActor
    struct SettingsViewModelTests {
        @Test("Success: toggle calls setEnabled and clears error")
        func successToggle() {
            let fake = FakeAutoLaunchManager(stubbedEnabled: false, shouldThrow: false)
            let vm = SettingsViewModel(autoLaunchManager: fake)
            vm.autoLaunchEnabled = true

            #expect(fake.lastSetValue == true)
            #expect(vm.autoLaunchEnabled == true)
            #expect(vm.autoLaunchError == nil)
            UserDefaults.standard.removeObject(forKey: "AutoLaunchEnabled")
        }

        @Test("Failure: autoLaunchError is set and toggle reverts to previous value")
        func failureToggle() {
            let fake = FakeAutoLaunchManager(stubbedEnabled: false, shouldThrow: true)
            let vm = SettingsViewModel(autoLaunchManager: fake)
            // Force a known stored state before the test
            UserDefaults.standard.set(false, forKey: "AutoLaunchEnabled")
            // Attempting to set true will fail and must revert to false
            vm.autoLaunchEnabled = true

            #expect(vm.autoLaunchEnabled == false, "Toggle must revert to false on failure")
            #expect(vm.autoLaunchError == "Fake launch error")
            UserDefaults.standard.removeObject(forKey: "AutoLaunchEnabled")
        }

        @Test("Next success after failure clears the error")
        func successClearsError() {
            let fake = FakeAutoLaunchManager(stubbedEnabled: false, shouldThrow: true)
            let vm = SettingsViewModel(autoLaunchManager: fake)
            UserDefaults.standard.set(false, forKey: "AutoLaunchEnabled")
            vm.autoLaunchEnabled = true // fails -> error set
            #expect(vm.autoLaunchError != nil)

            // Allow success
            fake.shouldThrow = false
            vm.autoLaunchEnabled = true // succeeds
            #expect(vm.autoLaunchError == nil)
            UserDefaults.standard.removeObject(forKey: "AutoLaunchEnabled")
        }

        @Test("Init sync task does not call setEnabled (read-only sync)")
        func initSyncDoesNotCallSetEnabled() async {
            let fake = FakeAutoLaunchManager(stubbedEnabled: true)
            _ = SettingsViewModel(autoLaunchManager: fake)
            // Use deterministic wait instead of fixed sleep (J2g)
            let didSettle = await TestHelpers.eventually(timeout: 2.0) {
                await MainActor.run { fake.setEnabledCallCount == 0 }
            }
            #expect(didSettle, "init must not call setEnabled during sync")
            UserDefaults.standard.removeObject(forKey: "AutoLaunchEnabled")
        }
    }
}
