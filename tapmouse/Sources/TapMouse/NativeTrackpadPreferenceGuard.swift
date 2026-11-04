import Foundation
import TapMouseCore

final class NativeTrackpadPreferenceGuard: @unchecked Sendable {
    static let shared = NativeTrackpadPreferenceGuard()
    static let absenceSentinel = "__TapMouse_Key_Absent__"

    typealias ValueType = PreferenceValueType

    struct PreferenceWrite: Sendable {
        var domain: String
        var key: String
        var valueType: ValueType
        var disabledValue: String
        var restoredFallbackValue: String
        var currentHost: Bool = false

        init(
            domain: String,
            key: String,
            valueType: ValueType,
            disabledValue: String,
            restoredFallbackValue: String,
            currentHost: Bool = false
        ) {
            self.domain = domain
            self.key = key
            self.valueType = valueType
            self.disabledValue = disabledValue
            self.restoredFallbackValue = restoredFallbackValue
            self.currentHost = currentHost
        }

        var backupKey: String {
            let scope = currentHost ? "currentHost" : "global"
            return "TapMouse.nativePreferenceBackup.\(scope).\(domain).\(key)"
        }
    }

    struct PreferenceGroup: Sendable {
        var name: String
        var gestures: [TrackpadGestureID]
        var writes: [PreferenceWrite]
    }

    private let backend: PreferenceBackend
    private let userDefaults: UserDefaults
    private let preferenceQueue = DispatchQueue(label: "com.tapmouse.native-trackpad-preferences")

    init(
        backend: PreferenceBackend = CFPreferencesBackend(),
        userDefaults: UserDefaults = .standard
    ) {
        self.backend = backend
        self.userDefaults = userDefaults
    }

    static var guardedGestures: Set<TrackpadGestureID> {
        Set(preferenceGroups.flatMap(\.gestures))
    }

    static func sync(with settings: TrackpadSettings) {
        shared.sync(with: settings)
    }

    static func restoreAll(timeout: TimeInterval = 3.0) {
        shared.restoreAll(timeout: timeout)
    }

    func sync(with settings: TrackpadSettings) {
        preferenceQueue.async { [self] in
            var didWrite = false

            for group in Self.preferenceGroups {
                let shouldDisableNative = group.gestures.contains { gesture in
                    // Chỉ gesture CÓ native default mới làm tắt cài đặt hệ thống (suppressesNativeDefault).
                    // Gesture không có native default (vd. chạm 4 ngón) không đụng tới preference hệ thống.
                    settings.mapping(for: gesture)?.suppressesNativeDefault == true
                }
                didWrite = sync(group, disableNative: shouldDisableNative) || didWrite
            }

            if didWrite {
                logCurrentValues()
            }
        }
    }

    func restoreAll(timeout: TimeInterval = 3.0) {
        if timeout <= 0 {
            preferenceQueue.async { [self] in
                var didWrite = false
                for group in Self.preferenceGroups {
                    didWrite = restore(group) || didWrite
                }

                if didWrite {
                    logCurrentValues()
                }
            }
            return
        }

        let semaphore = DispatchSemaphore(value: 0)
        preferenceQueue.async { [self] in
            var didWrite = false
            for group in Self.preferenceGroups {
                didWrite = restore(group) || didWrite
            }

            if didWrite {
                logCurrentValues()
            }
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + timeout)
    }

    private func sync(_ group: PreferenceGroup, disableNative: Bool) -> Bool {
        var didWrite = false

        for write in group.writes {
            if disableNative {
                rememberCurrentValueIfNeeded(for: write)
                didWrite = writeValue(write.disabledValue, for: write, groupName: group.name, mode: "disable") || didWrite
            } else {
                didWrite = restore(write, groupName: group.name) || didWrite
            }
        }

        return didWrite
    }

    private func restore(_ group: PreferenceGroup) -> Bool {
        var didWrite = false
        for write in group.writes {
            didWrite = restore(write, groupName: group.name) || didWrite
        }
        return didWrite
    }

    private func restore(_ write: PreferenceWrite, groupName: String) -> Bool {
        guard let value = userDefaults.string(forKey: write.backupKey) else {
            // No surviving backup.
            guard currentValueMatches(write.disabledValue, for: write) else {
                return false
            }
            return writeValue(write.restoredFallbackValue, for: write, groupName: groupName, mode: "restore-fallback")
        }

        let didRestore: Bool
        if value == Self.absenceSentinel {
            didRestore = deleteValue(for: write, groupName: groupName)
            if backend.read(domain: write.domain, key: write.key, currentHost: write.currentHost) == nil {
                userDefaults.removeObject(forKey: write.backupKey)
            }
        } else {
            didRestore = writeValue(value, for: write, groupName: groupName, mode: "restore")
            if currentValueMatches(value, for: write) {
                userDefaults.removeObject(forKey: write.backupKey)
            }
        }
        return didRestore
    }

    private func deleteValue(for write: PreferenceWrite, groupName: String) -> Bool {
        if backend.read(domain: write.domain, key: write.key, currentHost: write.currentHost) == nil {
            TapMouseFileLog.shared.write("Native gesture restore-delete: \(groupName) \(write.domain) \(write.key) already absent")
            return false
        }
        let status = backend.delete(domain: write.domain, key: write.key, currentHost: write.currentHost)
        TapMouseFileLog.shared.write("Native gesture restore-delete: \(groupName) \(write.domain) \(write.key) status=\(status)")
        return status
    }

    @discardableResult
    private func writeValue(
        _ value: String,
        for write: PreferenceWrite,
        groupName: String,
        mode: String
    ) -> Bool {
        if currentValueMatches(value, for: write) {
            TapMouseFileLog.shared.write("Native gesture \(mode): \(groupName) \(write.domain) \(write.key) already \(value)")
            return false
        }

        let status = backend.write(
            domain: write.domain,
            key: write.key,
            value: value,
            valueType: write.valueType,
            currentHost: write.currentHost
        )
        TapMouseFileLog.shared.write("Native gesture \(mode): \(groupName) \(write.domain) \(write.key)=\(value) status=\(status)")
        return status
    }

    private func currentValueMatches(_ expected: String, for write: PreferenceWrite) -> Bool {
        guard let current = backend.read(domain: write.domain, key: write.key, currentHost: write.currentHost) else {
            return false
        }
        switch write.valueType {
        case .int:
            return current == expected
        case .bool:
            return normalizedBool(current) == normalizedBool(expected)
        }
    }

    private func normalizedBool(_ value: String) -> Bool? {
        switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "true", "yes":
            true
        case "0", "false", "no":
            false
        default:
            nil
        }
    }

    private func rememberCurrentValueIfNeeded(for write: PreferenceWrite) {
        guard userDefaults.string(forKey: write.backupKey) == nil else {
            return
        }

        if let value = backend.read(domain: write.domain, key: write.key, currentHost: write.currentHost) {
            userDefaults.set(value, forKey: write.backupKey)
        } else {
            userDefaults.set(Self.absenceSentinel, forKey: write.backupKey)
        }
    }

    private func logCurrentValues() {
        for group in Self.preferenceGroups {
            for write in group.writes {
                let value = backend.read(domain: write.domain, key: write.key, currentHost: write.currentHost) ?? "<nil>"
                TapMouseFileLog.shared.write("Native gesture pref \(group.name) \(write.domain) \(write.key) => \(value)")
            }
        }
    }
}
