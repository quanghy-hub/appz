import AppKit
import ApplicationServices
import Foundation

/// Bộ chặn sự kiện phím mức ưu tiên cao nhất trên macOS (.cghidEventTap / .headInsertEventTap).
/// Đảm bảo khi đang trong chế độ gán phím:
/// 1. Có quyền ưu tiên cao nhất trong toàn bộ hệ thống (đứng trước WindowServer, Spotlight, Mission Control, App Menus).
/// 2. Chặn hoàn toàn (swallow/consume bằng cách trả về nil) mọi kích hoạt phím khác để không làm gián đoạn việc gán phím.
public final class AppzHighPriorityEventTap: @unchecked Sendable {
    public typealias EventHandler = @Sendable (NSEvent.EventType, UInt16, NSEvent.ModifierFlags, String?) -> Bool

    /// Describes the active interception mode of the event tap.
    public enum Mode: Sendable, Equatable {
        case stopped
        case hidTap
        case sessionTap
        case localMonitorOnly
    }

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var localMonitor: Any?
    private let onEvent: EventHandler
    private let lock = NSLock()

    /// The current interception mode. Protected by `lock`.
    public private(set) var mode: Mode = .stopped

    /// Khởi tạo với handler. Nếu handler trả về `true` nghĩa là sự kiện đã được tiêu thụ và cần CHẶN HOÀN TOÀN (return nil).
    public init(onEvent: @escaping EventHandler) {
        self.onEvent = onEvent
    }

    deinit {
        stop()
    }

    /// `charactersIgnoringModifiers` ném NSInternalInconsistencyException với sự kiện không phải phím
    /// (flagsChanged khi bấm ⌘/⇧/⌥/⌃). Ngoại lệ văng giữa callback event tap làm hỏng vòng lặp sự kiện
    /// của app, nên chỉ đọc ký tự với keyDown/keyUp.
    static func keyCharacters(of event: NSEvent) -> String? {
        switch event.type {
        case .keyDown, .keyUp:
            event.charactersIgnoringModifiers
        default:
            nil
        }
    }

    /// Bắt đầu lắng nghe và chặn sự kiện ở mức cao nhất
    public func start() {
        lock.lock()
        defer { lock.unlock() }

        guard eventTap == nil, localMonitor == nil else { return }

        let eventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        let userInfo = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())

        let callback: CGEventTapCallBack = { _, type, event, info in
            guard let info else {
                return Unmanaged.passUnretained(event)
            }
            let tap = Unmanaged<AppzHighPriorityEventTap>.fromOpaque(info).takeUnretainedValue()

            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let machPort = tap.eventTap {
                    CGEvent.tapEnable(tap: machPort, enable: true)
                }
                return Unmanaged.passUnretained(event)
            }

            if let nsEvent = NSEvent(cgEvent: event) {
                let consumed = tap.onEvent(
                    nsEvent.type,
                    nsEvent.keyCode,
                    nsEvent.modifierFlags,
                    AppzHighPriorityEventTap.keyCharacters(of: nsEvent)
                )
                if consumed {
                    // QUYỀN ƯU TIÊN CAO NHẤT: Trả về nil để nuốt/chặn hoàn toàn sự kiện khỏi hệ thống và các app khác!
                    return nil
                }
            }
            return Unmanaged.passUnretained(event)
        }

        // 1. Thử tạo HID Event Tap ưu tiên cao nhất (.headInsertEventTap tại .cghidEventTap)
        if let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(eventMask),
            callback: callback,
            userInfo: userInfo
        ) {
            mode = .hidTap
            eventTap = tap
            if let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) {
                runLoopSource = source
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            }
            CGEvent.tapEnable(tap: tap, enable: true)
            return
        }

        // 2. Dự phòng 1: Thử tạo Session Event Tap (.headInsertEventTap tại .cgSessionEventTap)
        if let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(eventMask),
            callback: callback,
            userInfo: userInfo
        ) {
            mode = .sessionTap
            eventTap = tap
            if let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) {
                runLoopSource = source
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            }
            CGEvent.tapEnable(tap: tap, enable: true)
            return
        }

        // 3. Dự phòng 2: Local Event Monitor
        mode = .localMonitorOnly
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
                let consumed = self.onEvent(
                    event.type,
                    event.keyCode,
                    event.modifierFlags,
                    AppzHighPriorityEventTap.keyCharacters(of: event)
                )
                return consumed ? nil : event
            }
        }
    }

    /// Dừng chặn và hủy event tap
    public func stop() {
        lock.lock()
        defer { lock.unlock() }

        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            self.eventTap = nil
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            self.runLoopSource = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        mode = .stopped
    }
}
