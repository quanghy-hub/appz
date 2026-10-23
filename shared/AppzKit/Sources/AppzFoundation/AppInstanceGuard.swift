import AppKit
import Foundation

/// Đảm bảo mỗi app Appz chỉ chạy một bản. Luôn bỏ qua khi đang chạy test.
public enum AppInstanceGuard {
    public enum Policy: Sendable {
        /// Giữ bản đang chạy (đưa nó lên trước), bản vừa mở tự thoát.
        case keepExisting
        /// Tắt các bản đang chạy, bản vừa mở chạy tiếp (ví dụ chạy bản vừa build).
        case replaceExisting
    }

    /// Tiến trình đang là test host (XCTest / Swift Testing).
    public static var isRunningTests: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestBundlePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }

    /// Trả về `false` khi tiến trình hiện tại nên thoát vì đã có bản khác đang chạy.
    @MainActor
    public static func shouldContinueLaunching(policy: Policy = .keepExisting) -> Bool {
        guard !isRunningTests, let bundleIdentifier = Bundle.main.bundleIdentifier else { return true }

        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .filter { $0 != NSRunningApplication.current && !$0.isTerminated }

        switch policy {
        case .keepExisting:
            guard let existing = others.first else { return true }
            existing.activate(options: [])
            return false
        case .replaceExisting:
            others.forEach { $0.forceTerminate() }
            // Đợi bản cũ thoát hẳn để bản mới đăng ký event tap / hotkey không bị bản cũ còn giữ.
            // Hỏi thẳng kernel bằng kill(pid, 0): `isTerminated` chỉ cập nhật qua main run loop, chưa chạy lúc main().
            let pids = others.map(\.processIdentifier)
            wait(timeout: 2) { pids.allSatisfy { kill($0, 0) != 0 } }
            return true
        }
    }

    /// Kiểm tra `condition` mỗi 50ms cho tới khi đúng hoặc hết `timeout`; trả về `condition` lúc kết thúc.
    @discardableResult
    static func wait(timeout: TimeInterval, until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        return condition()
    }
}
