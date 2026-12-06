import AppKit
@testable import AppzHotKey
import Testing

/// Chứng minh `Sendable` thật của `AppzHighPriorityEventTap` (không còn `@unchecked Sendable`): `start()`/`stop()`
/// từ nhiều luồng phải luôn để lại `mode` nhất quán, không crash và không rò rỉ handle.
/// Seam `FakeEventTapInstaller` thay `CGEvent.tapCreate` nên không mở event tap thật trong test.
@Suite("AppzHighPriorityEventTap concurrency")
struct AppzHighPriorityEventTapConcurrencyTests {
    @Test
    func modeStaysConsistentUnderConcurrentStartStop() async {
        let installer = FakeEventTapInstaller()
        let tap = AppzHighPriorityEventTap(onEvent: { _, _, _, _ in false }, installer: installer)

        // `tap` được capture trong task @Sendable: chỉ compile được khi tap thực sự Sendable.
        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 6 {
                group.addTask {
                    for _ in 0 ..< 4 {
                        tap.start()
                        _ = tap.mode
                        tap.stop()
                    }
                }
            }
        }

        tap.stop()
        #expect(tap.mode == .stopped)
        #expect(installer.liveHandleCount == 0)
    }

    /// Chế độ dự phòng local monitor phải được gỡ khi `stop()` chạy trước khi monitor kịp cài
    /// (trước đây handle bị lạc do cài trong `DispatchQueue.main.async`).
    @Test
    func stopBeforeFallbackMonitorInstallLeavesTapStopped() async {
        let installer = FakeEventTapInstaller(behaviour: .init(hidSucceeds: false, sessionSucceeds: false))
        let tap = AppzHighPriorityEventTap(onEvent: { _, _, _, _ in false }, installer: installer)

        // start/stop từ luồng nền: nhánh local monitor phải hop về main thread, stop() có thể chạy trước.
        await Task.detached {
            tap.start()
            tap.stop()
        }.value

        // Cho khối hop-about-main (nếu có) cơ hội chạy: nếu nó cài monitor sau stop() thì mode sẽ sai.
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(tap.mode == .stopped)
        #expect(installer.liveMonitorCount == 0)
        tap.stop()
        #expect(tap.mode == .stopped)
    }
}
