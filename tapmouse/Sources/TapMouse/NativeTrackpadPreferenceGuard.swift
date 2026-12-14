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
    /// Bảo vệ state của restore: `restoreAll` chỉ thực sự restore **một lần** cho mỗi lượt disable;
    /// gọi lại (vd. pause() rồi applicationWillTerminate) chỉ xếp một barrier rỗng để drain queue.
    private let stateLock = NSLock()
    private var isRestoreInFlight = false
    private var hasPendingDisableWrites = false
    /// Backup keys this process actually disabled (guarded by stateLock). The hardcoded
    /// fallback may only be applied for these: a current value equal to the disabled
    /// value may simply be the user's own setting and must never be clobbered.
    private var disabledByThisProcess: Set<String> = []

    init(
        backend: PreferenceBackend = CFPreferencesBackend(),
        userDefaults: UserDefaults = .standard
    ) {
        self.backend = backend
        self.userDefaults = userDefaults
    }

    // #41: precomputed once (was recomputed from groups on every access).
    static let guardedGestures: Set<TrackpadGestureID> = Set(preferenceGroups.flatMap(\.gestures))

    static func sync(with settings: TrackpadSettings) {
        shared.sync(with: settings)
    }

    /// Mặc định **không block**: restore chạy trên queue riêng (bounded bởi I/O của backend).
    /// Quit path không được phép chặn main thread bằng semaphore.
    static func restoreAll(timeout: TimeInterval = 0) {
        shared.restoreAll(timeout: timeout)
    }

    func sync(with settings: TrackpadSettings) {
        let runtimeEnabled = settings.runtimeEnabled
        preferenceQueue.async { [self] in
            var didWrite = false

            for group in Self.preferenceGroups {
                // Chỉ ghi preference hệ thống khi runtime THỰC SỰ bật (runtimeEnabled).
                // runtimeEnabled == false → không được tắt gesture hệ thống của người dùng.
                let shouldDisableNative = runtimeEnabled && group.gestures.contains { gesture in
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

    /// Restore preference hệ thống về giá trị backup.
    ///
    /// - Idempotent: chỉ lần gọi đầu tiên sau một lượt disable thực sự ghi; các lần sau chỉ drain queue
    ///   (để test/quit không phải chờ mà vẫn không ghi trùng).
    /// - `timeout <= 0`: không block caller (dùng ở quit path).
    /// - Mặc định blocking có trần 3s để giữ hành vi cũ khi gọi trực tiếp (test/utility); quit path
    ///   và `RuntimeManager` luôn truyền `timeout: 0`.
    func restoreAll(timeout: TimeInterval = 3.0) {
        let shouldRestore = beginRestore()

        if timeout <= 0 {
            preferenceQueue.async { [self] in
                if shouldRestore {
                    performRestore()
                }
                finishRestore(shouldRestore)
            }
            return
        }

        let semaphore = DispatchSemaphore(value: 0)
        preferenceQueue.async { [self] in
            if shouldRestore {
                performRestore()
            }
            finishRestore(shouldRestore)
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + timeout) == .timedOut {
            // Không để main thread chờ vô hạn: phần còn lại tiếp tục ở background.
            TapMouseFileLog.shared.write("Native gesture restore timed out after \(timeout)s (continues in background)")
        }
    }

    /// Cờ "đã disable native preference" — chỉ khi có mới thực sự restore.
    private func markRestoreNeeded() {
        stateLock.lock()
        hasPendingDisableWrites = true
        stateLock.unlock()
    }

    private func markDisabledByThisProcess(_ write: PreferenceWrite) {
        stateLock.lock()
        disabledByThisProcess.insert(write.backupKey)
        stateLock.unlock()
    }

    /// Returns and consumes the "this process disabled it" mark for one write.
    private func consumeDisabledByThisProcess(_ write: PreferenceWrite) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return disabledByThisProcess.remove(write.backupKey) != nil
    }

    @discardableResult
    private func beginRestore() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard hasPendingDisableWrites, !isRestoreInFlight else {
            return false
        }
        isRestoreInFlight = true
        hasPendingDisableWrites = false
        return true
    }

    private func finishRestore(_ didRestore: Bool) {
        guard didRestore else { return }
        stateLock.lock()
        isRestoreInFlight = false
        stateLock.unlock()
    }

    private func performRestore() {
        var didWrite = false
        for group in Self.preferenceGroups {
            didWrite = restore(group) || didWrite
        }

        if didWrite {
            logCurrentValues()
        }
        TapMouseFileLog.shared.write("Native gesture restore finished (wrote=\(didWrite ? 1 : 0))")
    }

    private func sync(_ group: PreferenceGroup, disableNative: Bool) -> Bool {
        var didWrite = false

        for write in group.writes {
            if disableNative {
                markRestoreNeeded()
                markDisabledByThisProcess(write)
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
        let disabledByUs = consumeDisabledByThisProcess(write)
        guard let value = userDefaults.string(forKey: write.backupKey) else {
            // No surviving backup. Hardcoded fallback ONLY when this process actually
            // disabled the write: current == disabled alone may be the user's own
            // setting — never clobber it. (A backup existing is handled below.)
            guard disabledByUs, currentValueMatches(write.disabledValue, for: write) else {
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
            return normalizedPreferenceBool(current) == normalizedPreferenceBool(expected)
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
