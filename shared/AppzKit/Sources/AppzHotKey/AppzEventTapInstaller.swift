import AppKit
import ApplicationServices
import Foundation

/// Vị trí cài event tap toàn hệ thống — tương ứng các `CGEventTapLocation` mà AppzKit sử dụng.
/// Tách thành enum riêng để seam cài đặt không lộ C API ra ngoài module.
enum AppzEventTapLocation: Sendable, Equatable {
    /// `.cghidEventTap`: mức ưu tiên cao nhất, đứng trước WindowServer (đường đi chính).
    case hid
    /// `.cgSessionEventTap`: dự phòng khi OS từ chối HID tap (thiếu quyền Trợ năng...).
    case session
}

/// Handle của một event tap đã cài. Production bọc `CFMachPort` + run loop source;
/// test dùng double để đếm/khẳng định lifecycle mà không mở tap thật.
protocol AppzEventTapHandle: AnyObject {
    /// Bật/tắt nhận sự kiện (production: `CGEvent.tapEnable`).
    func setEnabled(_ enabled: Bool)
    /// Giải phóng tài nguyên đã cấp (production: gỡ run loop source khỏi main run loop).
    func invalidate()
}

/// Seam trên các primitive của event tap: `CGEvent.tapCreate` và `NSEvent` local monitor.
///
/// `AppzHighPriorityEventTap` chỉ nói chuyện với protocol này, nhờ đó:
/// - lifecycle `start()`/`stop()` test được (kể cả soak 200 vòng) mà không cần tap thật,
/// - phần C API (`CGEventTapCallBack`, run loop source) nằm gọn trong `SystemEventTapInstaller`.
protocol AppzEventTapInstaller: Sendable {
    /// Thử cài một tap toàn hệ thống tại `location`. Trả nil khi OS từ chối để caller fallback.
    /// - Parameters:
    ///   - callback: callback C do `AppzHighPriorityEventTap` dựng; `userInfo` là con trỏ chưa retain tới tap đó.
    func installSystemTap(
        location: AppzEventTapLocation,
        eventMask: CGEventMask,
        callback: @escaping CGEventTapCallBack,
        userInfo: UnsafeMutableRawPointer
    ) -> (any AppzEventTapHandle)?

    /// Cài local monitor (chế độ dự phòng). Trả token để gỡ lại, nil khi OS không cấp monitor.
    func addLocalMonitor(handler: @escaping @Sendable (NSEvent) -> Bool) -> Any?

    /// Gỡ local monitor đã cài từ token.
    func removeLocalMonitor(_ monitor: Any)
}

/// Cài đặt thật trên AppKit/ApplicationServices. Không trạng thái nên `Sendable` tự nhiên.
struct SystemEventTapInstaller: AppzEventTapInstaller {
    func installSystemTap(
        location: AppzEventTapLocation,
        eventMask: CGEventMask,
        callback: @escaping CGEventTapCallBack,
        userInfo: UnsafeMutableRawPointer
    ) -> (any AppzEventTapHandle)? {
        let tapLocation: CGEventTapLocation = location == .hid ? .cghidEventTap : .cgSessionEventTap
        guard
            let port = CGEvent.tapCreate(
                tap: tapLocation,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: eventMask,
                callback: callback,
                userInfo: userInfo
            )
        else { return nil }

        // Source phải nằm trên main run loop: callback vì thế chạy trên main thread (điều kiện để
        // `AppzShortcutRecorder` xử lý sự kiện trong `MainActor.assumeIsolated`).
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        return SystemEventTapHandle(port: port, runLoopSource: source)
    }

    func addLocalMonitor(handler: @escaping @Sendable (NSEvent) -> Bool) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { event in
            handler(event) ? nil : event
        }
    }

    func removeLocalMonitor(_ monitor: Any) {
        NSEvent.removeMonitor(monitor)
    }
}

/// Handle thật: giữ `CFMachPort` và run loop source của một tap đã cài.
final class SystemEventTapHandle: AppzEventTapHandle {
    private let port: CFMachPort
    private let runLoopSource: CFRunLoopSource?

    init(port: CFMachPort, runLoopSource: CFRunLoopSource?) {
        self.port = port
        self.runLoopSource = runLoopSource
    }

    func setEnabled(_ enabled: Bool) {
        CGEvent.tapEnable(tap: port, enable: enabled)
    }

    func invalidate() {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        CFMachPortInvalidate(port)
    }
}
