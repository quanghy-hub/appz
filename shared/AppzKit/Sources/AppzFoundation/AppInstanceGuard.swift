import AppKit
import Foundation

/// Đảm bảo mỗi app Appz chỉ chạy một bản. Luôn bỏ qua khi đang chạy test.
public enum AppInstanceGuard {
    /// Thời gian tối đa chờ bản cũ thoát hẳn trước khi bản mới tiếp tục khởi động.
    public static let replaceExistingWaitTimeout: TimeInterval = 2
    /// Nhịp kiểm tra điều kiện trong lúc chờ (giữa hai nhịp main thread vẫn xử lý sự kiện).
    static let waitPollInterval: TimeInterval = 0.05

    public enum Policy: Sendable {
        /// Giữ bản đang chạy (đưa nó lên trước), bản vừa mở tự thoát.
        case keepExisting
        /// Tắt các bản đang chạy, bản vừa mở chạy tiếp (ví dụ chạy bản vừa build).
        case replaceExisting
    }

    /// Tiến trình đang là test host (XCTest / Swift Testing).
    public static var isRunningTests: Bool {
        let environment = ProcessInfo.processInfo.environment
        if environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestBundlePath"] != nil
            || NSClassFromString("XCTestCase") != nil
        {
            return true
        }
        // SwiftPM chạy test qua helper với các cờ này (kể cả khi XCTest không được link).
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("--test-bundle-path") || arguments.contains("--testing-library")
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
            wait(timeout: replaceExistingWaitTimeout) { pids.allSatisfy { kill($0, 0) != 0 } }
            return true
        }
    }

    /// Thời gian còn lại tới `deadline`, luôn >= 0 để không truyền khoảng âm cho RunLoop.
    static func remainingTime(until deadline: Date, now: Date = Date()) -> TimeInterval {
        max(0, deadline.timeIntervalSince(now))
    }

    /// Kiểm tra `condition` mỗi `waitPollInterval` cho tới khi đúng hoặc hết `timeout`; trả về `condition` lúc kết thúc.
    /// Dùng `RunLoop.run(until:)` thay vì `Thread.sleep`: khi gọi trên main thread (lúc app khởi động) run loop vẫn
    /// xử lý sự kiện, app không bị treo cứng suốt thời gian chờ.
    @discardableResult
    static func wait(timeout: TimeInterval, until condition: () -> Bool) -> Bool {
        if condition() {
            return true
        }
        let deadline = Date().addingTimeInterval(max(0, timeout))
        while true {
            let remaining = remainingTime(until: deadline)
            guard remaining > 0 else { break }
            RunLoop.current.run(until: Date().addingTimeInterval(min(waitPollInterval, remaining)))
            if condition() {
                return true
            }
        }
        return condition()
    }
}
