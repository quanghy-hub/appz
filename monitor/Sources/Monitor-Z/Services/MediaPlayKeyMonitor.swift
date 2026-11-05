import AppKit
import IOKit

// MARK: - NSEvent monitor injection protocol

/// Abstracts NSEvent global/local monitor registration so it can be replaced in tests.
/// Opaque monitor tokens are represented as `AnyObject` (matching NSEvent's own return type).
@MainActor
protocol NSEventMonitoring {
    /// Equivalent to `NSEvent.addGlobalMonitorForEvents(matching:handler:)`.
    func addGlobalMonitor(
        matching mask: NSEvent.EventTypeMask,
        handler: @escaping (NSEvent) -> Void
    ) -> AnyObject?

    /// Equivalent to `NSEvent.addLocalMonitorForEvents(matching:handler:)`.
    func addLocalMonitor(
        matching mask: NSEvent.EventTypeMask,
        handler: @escaping (NSEvent) -> NSEvent?
    ) -> AnyObject?

    /// Equivalent to `NSEvent.removeMonitor(_:)`.
    func removeMonitor(_ monitorObject: AnyObject)
}

/// Live implementation that delegates to NSEvent class methods.
@MainActor
struct LiveNSEventMonitoring: NSEventMonitoring {
    func addGlobalMonitor(
        matching mask: NSEvent.EventTypeMask,
        handler: @escaping (NSEvent) -> Void
    ) -> AnyObject? {
        NSEvent.addGlobalMonitorForEvents(matching: mask, handler: handler) as AnyObject?
    }

    func addLocalMonitor(
        matching mask: NSEvent.EventTypeMask,
        handler: @escaping (NSEvent) -> NSEvent?
    ) -> AnyObject? {
        NSEvent.addLocalMonitorForEvents(matching: mask, handler: handler) as AnyObject?
    }

    func removeMonitor(_ monitorObject: AnyObject) {
        NSEvent.removeMonitor(monitorObject)
    }
}

// MARK: - PlayKeyMonitoring protocol

/// Protocol seam for the media Play key monitor, enabling injection in tests.
@MainActor
protocol PlayKeyMonitoring: AnyObject {
    var onPlayPressed: (() -> Void)? { get set }
    @discardableResult
    func start() -> Bool
    func stop()
}

// MARK: - MediaPlayKeyMonitor

@MainActor
final class MediaPlayKeyMonitor: PlayKeyMonitoring {
    var onPlayPressed: (() -> Void)?

    private var globalMonitor: AnyObject?
    private var localMonitor: AnyObject?
    private let eventMonitoring: NSEventMonitoring

    init(eventMonitoring: NSEventMonitoring = LiveNSEventMonitoring()) {
        self.eventMonitoring = eventMonitoring
    }

    @discardableResult
    func start() -> Bool {
        guard globalMonitor == nil, localMonitor == nil else {
            return true
        }

        globalMonitor = eventMonitoring.addGlobalMonitor(matching: .systemDefined) { [weak self] event in
            guard Self.isInitialPlayPress(data1: event.data1) else { return }
            Task { @MainActor in
                self?.onPlayPressed?()
            }
        }

        localMonitor = eventMonitoring.addLocalMonitor(matching: .systemDefined) { [weak self] event in
            if Self.isInitialPlayPress(data1: event.data1) {
                self?.onPlayPressed?()
            }
            return event
        }

        // All-or-nothing: if either monitor failed to install, roll back and report failure.
        guard globalMonitor != nil, localMonitor != nil else {
            stop()
            return false
        }
        return true
    }

    func stop() {
        if let globalMonitor {
            eventMonitoring.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            eventMonitoring.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
    }

    /// Explicit cleanup for deinit safety - must be called on MainActor before deallocation
    func cleanup() {
        stop()
    }

    static func isInitialPlayPress(data1: Int) -> Bool {
        let keyCode = (data1 & 0xFFFF_0000) >> 16
        let keyFlags = data1 & 0x0000_FFFF
        let keyState = (keyFlags & 0xFF00) >> 8
        let isRepeat = (keyFlags & 0x1) == 1

        // 0xA is the key-down state used by NX_SYSDEFINED media events.
        return keyCode == NX_KEYTYPE_PLAY && keyState == 0xA && !isRepeat
    }

    isolated deinit {
        stop()
    }
}
