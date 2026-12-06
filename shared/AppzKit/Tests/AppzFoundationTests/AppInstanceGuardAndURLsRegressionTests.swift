import AppKit
@testable import AppzFoundation
import Testing

// MARK: - AppInstanceGuard wait

@Suite("AppInstanceGuard wait")
struct AppInstanceGuardWaitTests {
    @Test
    func replaceExistingTimeoutIsCappedAtTwoSeconds() {
        #expect(AppInstanceGuard.replaceExistingWaitTimeout == 2)
    }

    @Test
    func remainingTimeIsNeverNegative() {
        let now = Date()
        #expect(AppInstanceGuard.remainingTime(until: now.addingTimeInterval(1.5), now: now) == 1.5)
        #expect(AppInstanceGuard.remainingTime(until: now, now: now) == 0)
        // Deadline đã qua: kẹp về 0 để không truyền khoảng âm cho RunLoop.
        #expect(AppInstanceGuard.remainingTime(until: now.addingTimeInterval(-5), now: now) == 0)
    }

    @Test
    func waitStopsWhenConditionBecomesTrue() {
        var calls = 0
        let start = Date()
        #expect(AppInstanceGuard.wait(timeout: 2) {
            calls += 1
            return calls >= 3
        })
        // Không được chạm trần 2s khi điều kiện đã đúng.
        #expect(Date().timeIntervalSince(start) < 1.5)
    }

    @Test
    func waitHonoursTimeoutCap() {
        let start = Date()
        #expect(!AppInstanceGuard.wait(timeout: 0.3) { false })
        let elapsed = Date().timeIntervalSince(start)
        #expect(elapsed >= 0.3)
        #expect(elapsed < 1.0)
    }

    @Test
    func waitReturnsImmediatelyForNegativeTimeout() {
        let start = Date()
        #expect(!AppInstanceGuard.wait(timeout: -1) { false })
        #expect(Date().timeIntervalSince(start) < 0.1)
    }

    @Test
    func waitServicesRunLoopInsteadOfSleeping() {
        // RunLoop.run(until:) thay cho Thread.sleep: run loop hiện tại vẫn xử lý timer trong lúc chờ.
        var timerFired = false
        let timer = Timer(timeInterval: 0.01, repeats: false) { _ in timerFired = true }
        RunLoop.current.add(timer, forMode: .default)

        _ = AppInstanceGuard.wait(timeout: 1) { false }

        #expect(timerFired)
    }
}

// MARK: - SystemSettingsURLs

@Suite("SystemSettingsURLs")
struct SystemSettingsURLsTests {
    @Test
    func allURLsAreWellFormed() {
        let urls: [(name: String, url: URL)] = [
            ("accessibility", SystemSettingsURLs.accessibility),
            ("inputMonitoring", SystemSettingsURLs.inputMonitoring),
            ("screenCapture", SystemSettingsURLs.screenCapture),
            ("automation", SystemSettingsURLs.automation),
            ("keyboard", SystemSettingsURLs.keyboard)
        ]
        for entry in urls {
            #expect(!entry.url.absoluteString.isEmpty, "\(entry.name) rỗng")
            #expect(entry.url.scheme == "x-apple.systempreferences", "\(entry.name) sai scheme: \(entry.url.scheme ?? "nil")")
        }
    }

    @Test
    func expectedPanes() {
        #expect(SystemSettingsURLs.accessibility.absoluteString.contains("Privacy_Accessibility"))
        #expect(SystemSettingsURLs.inputMonitoring.absoluteString.contains("Privacy_ListenEvent"))
        #expect(SystemSettingsURLs.screenCapture.absoluteString.contains("Privacy_ScreenCapture"))
        #expect(SystemSettingsURLs.automation.absoluteString.contains("Privacy_Automation"))
        #expect(SystemSettingsURLs.keyboard.absoluteString.contains("Keyboard-Settings"))
    }

    @Test
    func invalidInputFallsBackToSupportURLInsteadOfCrashing() {
        let fallback = SystemSettingsURLs.supportURL
        #expect(fallback.scheme == "https")
        #expect(fallback.host == "support.apple.com")
        // Chuỗi rỗng và chuỗi không có scheme đều không tạo URL hợp lệ -> dự phòng.
        #expect(SystemSettingsURLs.makeURL("") == fallback)
        #expect(SystemSettingsURLs.makeURL("không phải url") == fallback)
        #expect(SystemSettingsURLs.makeURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
            .scheme == "x-apple.systempreferences")
    }
}
