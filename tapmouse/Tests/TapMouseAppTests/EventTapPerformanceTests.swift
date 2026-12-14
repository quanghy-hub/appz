import CoreGraphics
import TapMouseCore
import XCTest

// MARK: - Performance guard: 20_000-event throughput for EventTapController

/// Đảm bảo handleForTesting() không vượt ngưỡng thời gian trên từng hot path.
/// Warm-up: 500 event trước khi đo. Ngưỡng được chỉnh sau khi chạy 5 lần liên tiếp.
final class EventTapPerformanceTests: XCTestCase {
    // MARK: Helpers

    private static let warmup = 500
    private static let count = 20000

    /// Tính percentile (0–100) từ mảng nanosecond đã được sort.
    private func percentile(_ sorted: [UInt64], _ percent: Double) -> UInt64 {
        guard !sorted.isEmpty else { return 0 }
        let idx = max(0, min(sorted.count - 1, Int((Double(sorted.count - 1) * percent / 100).rounded())))
        return sorted[idx]
    }

    /// In và trả về (p50, p99, max) tính bằng nanosecond.
    private func measure(label: String, samples: [UInt64]) -> (p50: UInt64, p99: UInt64, max: UInt64) {
        let sorted = samples.sorted()
        let p50 = percentile(sorted, 50)
        let p99 = percentile(sorted, 99)
        let mx = sorted.last ?? 0
        print("[\(label)] p50=\(p50)ns  p99=\(p99)ns  max=\(mx)ns")
        return (p50, p99, mx)
    }

    // MARK: - Case (a): mouseMoved, không có button xuống

    func testPerf_a_mouseMovedIdle() {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        // Settings mặc định: không layer nào armed
        let ctrl = makeController(
            sessionScheduler: scheduler,
            poster: poster
        )

        let pt = CGPoint(x: 300, y: 300)
        func makeMove(_ index: Int) -> CGEvent? {
            CGEvent(
                mouseEventSource: nil,
                mouseType: .mouseMoved,
                mouseCursorPosition: CGPoint(x: pt.x + CGFloat(index % 100), y: pt.y),
                mouseButton: .left
            )
        }

        // Warm-up
        for index in 0 ..< Self.warmup {
            if let ev = makeMove(index) {
                _ = ctrl.handleForTesting(type: .mouseMoved, event: ev)
            }
        }

        // Đo
        var samples = [UInt64]()
        samples.reserveCapacity(Self.count)
        for index in 0 ..< Self.count {
            guard let ev = makeMove(index) else { continue }
            let t0 = DispatchTime.now().uptimeNanoseconds
            _ = ctrl.handleForTesting(type: .mouseMoved, event: ev)
            let dt = DispatchTime.now().uptimeNanoseconds - t0
            samples.append(dt)
        }

        let (_, p99, mx) = measure(label: "mouseMoved-idle", samples: samples)
        XCTAssertLessThan(p99, 1_000_000, "p99 mouseMoved phải < 1 ms")
        XCTAssertLessThan(mx, 20_000_000, "max mouseMoved phải < 20 ms")
    }

    // MARK: - Case (b): scrollWheel, không layer armed

    func testPerf_b_scrollWheelNoLayer() {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        let ctrl = makeController(
            holdSettings: HoldComboSettings.default,
            sessionScheduler: scheduler,
            poster: poster
        )

        // Warm-up
        for delta in (0 ..< Self.warmup).map({ Int32($0 % 3 == 0 ? 1 : -1) }) {
            if let ev = makeDiscreteScroll(deltaY: delta) {
                _ = ctrl.handleForTesting(type: .scrollWheel, event: ev)
            }
        }

        // Đo
        var samples = [UInt64]()
        samples.reserveCapacity(Self.count)
        for index in 0 ..< Self.count {
            let delta: Int32 = (index % 2 == 0) ? 1 : -1
            guard let ev = makeDiscreteScroll(deltaY: delta) else { continue }
            let t0 = DispatchTime.now().uptimeNanoseconds
            _ = ctrl.handleForTesting(type: .scrollWheel, event: ev)
            let dt = DispatchTime.now().uptimeNanoseconds - t0
            samples.append(dt)
        }

        let (_, p99, mx) = measure(label: "scrollWheel-noLayer", samples: samples)
        XCTAssertLessThan(p99, 1_000_000, "p99 scrollWheel phải < 1 ms")
        XCTAssertLessThan(mx, 20_000_000, "max scrollWheel phải < 20 ms")
    }

    // MARK: - Case (c): rightMouseDragged trong forwarded drag (GA3: dùng .right vì left không thể là hold-combo primary)

    func testPerf_c_leftMouseDraggedForwarded() throws {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        // GA3 fix: dùng .right hold layer để session được tạo và đi qua session path.
        // .left có canBeHoldComboPrimary=false → không tạo session → chỉ đo pass-through, không phải session path.
        let holdSettings = makeHoldSettings(button: .right, enabled: true, tapActionDelayMS: 250)
        let ctrl = makeController(
            holdSettings: holdSettings,
            sessionScheduler: scheduler,
            poster: poster
        )

        // Bắt đầu right session và vượt ngưỡng để dragForwarded = true
        let origin = CGPoint(x: 200, y: 200)
        let downEv = try XCTUnwrap(makeMouseDown(.rightMouseDown, at: origin))
        ctrl.handleForTesting(type: .rightMouseDown, event: downEv)
        let threshPt = CGPoint(x: origin.x + 15, y: origin.y)
        let threshEv = try XCTUnwrap(makeMouseDrag(.rightMouseDragged, at: threshPt))
        ctrl.handleForTesting(type: .rightMouseDragged, event: threshEv)

        // Xác nhận dragForwarded = true (tức là đang đo đúng session path)
        XCTAssertTrue(
            ctrl.sessionCoordinator.activeSessions[.right]?.dragForwarded == true,
            "GA3: phải vượt ngưỡng drag trước khi đo — dragForwarded phải true"
        )

        // Warm-up (dragForwarded = true từ đây)
        for index in 0 ..< Self.warmup {
            let pt = CGPoint(x: threshPt.x + CGFloat(index % 50), y: threshPt.y)
            if let ev = makeMouseDrag(.rightMouseDragged, at: pt) {
                _ = ctrl.handleForTesting(type: .rightMouseDragged, event: ev)
            }
        }

        // Đo
        var samples = [UInt64]()
        samples.reserveCapacity(Self.count)
        for index in 0 ..< Self.count {
            let pt = CGPoint(x: threshPt.x + CGFloat(index % 100), y: threshPt.y)
            guard let ev = makeMouseDrag(.rightMouseDragged, at: pt) else { continue }
            let t0 = DispatchTime.now().uptimeNanoseconds
            _ = ctrl.handleForTesting(type: .rightMouseDragged, event: ev)
            let dt = DispatchTime.now().uptimeNanoseconds - t0
            samples.append(dt)
        }

        let (_, p99, mx) = measure(label: "rightDragged-forwarded", samples: samples)
        XCTAssertLessThan(p99, 1_000_000, "p99 rightDragged-forwarded phải < 1 ms")
        XCTAssertLessThan(mx, 20_000_000, "max rightDragged-forwarded phải < 20 ms")
    }

    // MARK: - Case (d): rapid down/up pairs cho primary button

    func testPerf_d_rapidDownUpPairs() {
        let scheduler = ManualScheduler()
        let poster = CapturingEventPoster()
        // Không bật single/double action để tránh scheduler side-effects
        let ctrl = makeController(
            holdSettings: HoldComboSettings.default,
            buttonSettings: ButtonActionSettings.default,
            sessionScheduler: scheduler,
            poster: poster
        )

        let pt = CGPoint(x: 150, y: 150)

        func sendPair() {
            if let down = makeMouseDown(.leftMouseDown, at: pt) {
                _ = ctrl.handleForTesting(type: .leftMouseDown, event: down)
            }
            if let up = makeMouseUp(.leftMouseUp, at: pt) {
                _ = ctrl.handleForTesting(type: .leftMouseUp, event: up)
            }
        }

        // Warm-up
        for _ in 0 ..< Self.warmup / 2 {
            sendPair()
        }

        // Đo: cada par emite 2 muestras (down + up)
        var samples = [UInt64]()
        samples.reserveCapacity(Self.count)
        let pairs = Self.count / 2
        for _ in 0 ..< pairs {
            if let down = makeMouseDown(.leftMouseDown, at: pt) {
                let t0 = DispatchTime.now().uptimeNanoseconds
                _ = ctrl.handleForTesting(type: .leftMouseDown, event: down)
                samples.append(DispatchTime.now().uptimeNanoseconds - t0)
            }
            if let up = makeMouseUp(.leftMouseUp, at: pt) {
                let t0 = DispatchTime.now().uptimeNanoseconds
                _ = ctrl.handleForTesting(type: .leftMouseUp, event: up)
                samples.append(DispatchTime.now().uptimeNanoseconds - t0)
            }
        }

        let (_, p99, mx) = measure(label: "rapidDownUp-primary", samples: samples)
        XCTAssertLessThan(p99, 1_000_000, "p99 rapidDownUp phải < 1 ms")
        XCTAssertLessThan(mx, 20_000_000, "max rapidDownUp phải < 20 ms")
    }
}
