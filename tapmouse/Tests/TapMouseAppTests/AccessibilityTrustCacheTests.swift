import TapMouseCore
import XCTest

/// Tests cho AccessibilityTrustCache (Item 1):
/// - cache làm mới khi nhận notification hệ thống
/// - cache làm mới theo fallback timer với ManualScheduler
/// - provider không được gọi mỗi lần kiểm tra — chỉ gọi khi refresh
final class AccessibilityTrustCacheTests: XCTestCase {
    // MARK: - Provider call count

    func testProviderIsNotCalledOnEachRead() {
        var callCount = 0
        let scheduler = ManualScheduler()
        let cache = AccessibilityTrustCache(scheduler: scheduler) {
            callCount += 1
            return true
        }

        cache.start()
        // start() gọi refresh() một lần
        let countAfterStart = callCount

        // Đọc nhiều lần — không gọi thêm provider
        for _ in 0 ..< 100 {
            _ = cache.isGranted
        }

        XCTAssertEqual(callCount, countAfterStart, "provider phải không được gọi thêm khi chỉ đọc isGranted")
        cache.stop()
    }

    // MARK: - Refresh on notification

    func testRefreshOnSystemNotification() {
        var granted = false
        let scheduler = ManualScheduler()
        let cache = AccessibilityTrustCache(scheduler: scheduler) { granted }

        cache.start()
        XCTAssertFalse(cache.isGranted)

        granted = true

        // Phát notification hệ thống để trigger refresh
        DistributedNotificationCenter.default().post(
            name: Notification.Name("com.apple.accessibility.api"),
            object: nil
        )
        // Pump the main run loop until the observer fires and updates the cache.
        let observed = waitUntil { cache.isGranted }
        XCTAssertTrue(observed, "cache phải refresh khi nhận notification com.apple.accessibility.api")
        cache.stop()
    }

    // MARK: - Refresh by fallback timer

    func testRefreshByFallbackTimer() {
        var granted = false
        var providerCallCount = 0
        let scheduler = ManualScheduler()
        let cache = AccessibilityTrustCache(scheduler: scheduler) {
            providerCallCount += 1
            return granted
        }

        cache.start()
        XCTAssertFalse(cache.isGranted)
        let countAfterStart = providerCallCount

        granted = true

        // Tiến thời gian 2 giây → fallback timer kích hoạt
        scheduler.advance(by: 2.0)

        XCTAssertTrue(cache.isGranted, "cache phải refresh sau 2 giây (fallback timer)")
        XCTAssertGreaterThan(providerCallCount, countAfterStart, "provider phải được gọi thêm qua timer")
        cache.stop()
    }

    func testFallbackTimerRepeatsAfterFirstFire() {
        var callCount = 0
        let scheduler = ManualScheduler()
        let cache = AccessibilityTrustCache(scheduler: scheduler) {
            callCount += 1
            return true
        }

        cache.start()
        let baseline = callCount

        scheduler.advance(by: 2.0)
        let afterFirst = callCount
        XCTAssertGreaterThan(afterFirst, baseline)

        scheduler.advance(by: 2.0)
        let afterSecond = callCount
        XCTAssertGreaterThan(afterSecond, afterFirst, "timer phải lặp lại sau mỗi 2 giây")
        cache.stop()
    }

    // MARK: - Stop cleans up timer

    func testStopCancelsFallbackTimer() {
        var callCount = 0
        let scheduler = ManualScheduler()
        let cache = AccessibilityTrustCache(scheduler: scheduler) {
            callCount += 1
            return false
        }

        cache.start()
        cache.stop()
        let afterStop = callCount

        // Tiến thời gian — timer đã bị cancel, không được fire
        scheduler.advance(by: 10.0)

        XCTAssertEqual(callCount, afterStop, "timer phải bị huỷ sau khi stop()")
    }

    // MARK: - Initial value reflects provider

    func testInitialValueReflectsProvider() {
        let scheduler = ManualScheduler()
        let cache = AccessibilityTrustCache(scheduler: scheduler) { true }
        cache.start()
        XCTAssertTrue(cache.isGranted)
        cache.stop()

        let cache2 = AccessibilityTrustCache(scheduler: scheduler) { false }
        cache2.start()
        XCTAssertFalse(cache2.isGranted)
        cache2.stop()
    }

    // MARK: - Refresh can be called manually (e.g., tap disabled)

    func testManualRefreshUpdatesCache() {
        var granted = false
        let scheduler = ManualScheduler()
        let cache = AccessibilityTrustCache(scheduler: scheduler) { granted }

        cache.start()
        XCTAssertFalse(cache.isGranted)

        granted = true
        cache.refresh()
        XCTAssertTrue(cache.isGranted, "refresh() gọi trực tiếp phải cập nhật cache ngay")
        cache.stop()
    }
}
