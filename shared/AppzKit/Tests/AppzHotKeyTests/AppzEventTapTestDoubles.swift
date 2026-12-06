import AppKit
import ApplicationServices
@testable import AppzHotKey
import Foundation
import os

// MARK: - Fake event tap handle

/// Handle giả: đếm số lần bật/tắt/giải phóng để khẳng định không rò rỉ tài nguyên.
/// Bộ đếm nằm trong lock vì soak test có nhánh chạy `start()`/`stop()` từ nhiều task song song.
final class FakeEventTapHandle: AppzEventTapHandle {
    private struct Counters {
        var enabled = 0
        var disabled = 0
        var invalidated = 0
    }

    private let counters = OSAllocatedUnfairLock(uncheckedState: Counters())

    var enableCount: Int {
        counters.withLock { $0.enabled }
    }

    var disableCount: Int {
        counters.withLock { $0.disabled }
    }

    var invalidateCount: Int {
        counters.withLock { $0.invalidated }
    }

    /// `true` khi tap đã được giải phóng (không còn rò rỉ handle).
    var isInvalidated: Bool {
        invalidateCount > 0
    }

    func setEnabled(_ enabled: Bool) {
        counters.withLockUnchecked { counters in
            if enabled {
                counters.enabled += 1
            } else {
                counters.disabled += 1
            }
        }
    }

    func invalidate() {
        counters.withLockUnchecked { $0.invalidated += 1 }
    }
}

// MARK: - Fake installer

/// Installer giả thay cho `CGEvent.tapCreate` + `NSEvent` local monitor: không mở tap thật trong test.
/// Ghi lại mọi lần cài/gỡ để soak test khẳng định "không rò rỉ monitor/handler" sau 200 vòng.
final class FakeEventTapInstaller: AppzEventTapInstaller {
    /// Hành vi mô phỏng OS từ chối cấp tap.
    struct Behaviour: Sendable {
        var hidSucceeds = true
        var sessionSucceeds = true
    }

    private struct State {
        var behaviour = Behaviour()
        var hidAttempts = 0
        var sessionAttempts = 0
        var handles: [FakeEventTapHandle] = []
        var monitorsAdded = 0
        var monitorsRemoved = 0
        var liveMonitors: [AnyObject] = []
        var monitorHandler: (@Sendable (NSEvent) -> Bool)?
    }

    private let state: OSAllocatedUnfairLock<State>

    init(behaviour: Behaviour = Behaviour()) {
        state = OSAllocatedUnfairLock(uncheckedState: State(behaviour: behaviour))
    }

    // MARK: Observations

    var hidAttempts: Int {
        state.withLock { $0.hidAttempts }
    }

    var sessionAttempts: Int {
        state.withLock { $0.sessionAttempts }
    }

    var createdHandles: [FakeEventTapHandle] {
        state.withLockUnchecked { $0.handles }
    }

    var createdHandleCount: Int {
        createdHandles.count
    }

    /// Số handle chưa `invalidate()` — phải luôn là 0 sau `stop()`.
    var liveHandleCount: Int {
        createdHandles.filter { !$0.isInvalidated }.count
    }

    var monitorsAdded: Int {
        state.withLock { $0.monitorsAdded }
    }

    var monitorsRemoved: Int {
        state.withLock { $0.monitorsRemoved }
    }

    /// Số local monitor còn cài — phải luôn là 0 sau `stop()`.
    var liveMonitorCount: Int {
        state.withLock { $0.liveMonitors.count }
    }

    /// Mô phỏng một sự kiện đi qua local monitor đã cài (chế độ dự phòng).
    /// - Returns: `true` khi handler nuốt sự kiện.
    @discardableResult
    func deliverToMonitor(_ event: NSEvent) -> Bool {
        let handler = state.withLockUnchecked { $0.monitorHandler }
        return handler?(event) ?? false
    }

    // MARK: AppzEventTapInstaller

    func installSystemTap(
        location: AppzEventTapLocation,
        eventMask _: CGEventMask,
        callback _: @escaping CGEventTapCallBack,
        userInfo _: UnsafeMutableRawPointer
    ) -> (any AppzEventTapHandle)? {
        let allowed = state.withLockUnchecked { state -> Bool in
            switch location {
            case .hid:
                state.hidAttempts += 1
                return state.behaviour.hidSucceeds
            case .session:
                state.sessionAttempts += 1
                return state.behaviour.sessionSucceeds
            }
        }
        guard allowed else { return nil }

        let handle = FakeEventTapHandle()
        state.withLockUnchecked { $0.handles.append(handle) }
        return handle
    }

    func addLocalMonitor(handler: @escaping @Sendable (NSEvent) -> Bool) -> Any? {
        state.withLockUnchecked { state in
            state.monitorsAdded += 1
            state.monitorHandler = handler
            let token = NSObject()
            state.liveMonitors.append(token)
            return token
        }
    }

    func removeLocalMonitor(_ monitor: Any) {
        let token = monitor as AnyObject
        state.withLockUnchecked { state in
            state.monitorsRemoved += 1
            state.liveMonitors.removeAll { $0 === token }
        }
    }
}
