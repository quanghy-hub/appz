import AppKit
import Foundation

/// Nhớ app gần nhất được đưa lên trước mà không phải chính app này, ví dụ để gửi phím tắt hay dán vào đúng app
/// sau khi người dùng bấm vào menu bar hoặc panel của app Appz.
@MainActor
public final class AppzFrontmostAppTracker {
    public private(set) var lastExternalApp: NSRunningApplication?
    /// Gọi khi `lastExternalApp` được cập nhật (kể cả lúc `start()` ghi nhận app đang ở trước).
    public var onChange: ((NSRunningApplication) -> Void)?

    private var observer: NSObjectProtocol?

    public nonisolated init() {}

    /// Bắt đầu theo dõi; gọi lại nhiều lần không đăng ký trùng.
    public func start() {
        stop()
        remember(NSWorkspace.shared.frontmostApplication)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                self?.remember(app)
            }
        }
    }

    public func stop() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        observer = nil
    }

    /// App khác với chính tiến trình này (so cả pid lẫn bundle id).
    public nonisolated static func isExternal(_ app: NSRunningApplication) -> Bool {
        app.processIdentifier != ProcessInfo.processInfo.processIdentifier
            && app.bundleIdentifier != Bundle.main.bundleIdentifier
    }

    private func remember(_ app: NSRunningApplication?) {
        guard let app, Self.isExternal(app) else { return }
        lastExternalApp = app
        onChange?(app)
    }
}
