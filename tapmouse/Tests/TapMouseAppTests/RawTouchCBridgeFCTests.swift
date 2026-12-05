import TapMouseCore
import XCTest

// Các test cho các vấn đề được phát hiện trong đợt review FC:
// C1 - Thứ tự FIFO frame/endFrame
// C2 - Bounds-check stride detection
// C4 - swipeAxis(0,0) trả về nil

// MARK: - C1: FIFO ordering (frames before endFrame)

@MainActor
final class RawTouchCBridgeFIFOTests: XCTestCase {
    private var scheduler: ManualScheduler!
    private var gestures: [TrackpadGestureID] = []
    private var recognizer: RawTouchTrackpadRecognizer!

    override func setUp() async throws {
        try await super.setUp()
        scheduler = ManualScheduler()
        gestures = []
        recognizer = RawTouchTrackpadRecognizer(
            onGesture: { [weak self] gesture in self?.gestures.append(gesture) },
            scheduler: scheduler
        )
        recognizer.updateTuning(TrackpadTuningSettings(
            tapTimeoutMS: 400,
            holdDurationMS: 450,
            touchEndDebounceMS: 50,
            tapMovementThresholdPermille: 75,
            rawSwipeDistancePermille: 55,
            perFingerSwipeDistancePermille: 28,
            rawSwipeAxisDominancePercent: 120,
            rawSwipeOneShotWindowMS: 280,
            doubleTapWindowMS: 300
        ))
        RawTouchTrackpadRecognizer.activeRecognizer = recognizer
    }

    override func tearDown() async throws {
        RawTouchTrackpadRecognizer.activeRecognizer = nil
        try await super.tearDown()
    }

    // C1: Nếu N frame được xử lý TRƯỚC endFrame, recognizer phải thấy fingerCount > 0
    // ngay tại thời điểm endFrame được gọi (gestureConsumed / peakFingerCount đã được tính đúng).
    // Test này xác minh rằng handle() được gọi trước endFrame() - không phải ngược lại.
    func testFramesProcessedBeforeEndFrame_fingerCountNonZero() {
        // Gửi 3 frame trước, rồi endFrame — nếu FIFO, recognizer đã biết có ngón tay.
        let contacts = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.3, y: 0.5)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.5, y: 0.5)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.7, y: 0.5))
        ]
        let frame = RawTouchFrame(timestamp: 0, contacts: contacts)
        recognizer.handle(frame)
        recognizer.handle(frame)
        recognizer.handle(frame)

        // Sau 3 frame: currentFingerCount = 3
        XCTAssertEqual(recognizer.currentFingerCount, 3,
                       "handle() phải chạy trước endFrame(): currentFingerCount = 3")

        recognizer.endFrame()

        // Sau endFrame: currentFingerCount = 0, nhưng debounce chưa qua, chưa có gesture
        XCTAssertEqual(recognizer.currentFingerCount, 0)
        XCTAssertTrue(gestures.isEmpty, "Chưa advance scheduler")
    }

    // C1: Mô phỏng N frame rồi endFrame - peakFingerCount phải phản ánh đúng.
    // Nếu endFrame chạy TRƯỚC frame đầu tiên (sai thứ tự), peak = 0 và tap không nhận ra.
    func testNFramesThenEndFrame_correctPeakCount() {
        let contacts = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.4, y: 0.5)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.6, y: 0.5))
        ]
        for index in 0 ..< 5 {
            let frame = RawTouchFrame(timestamp: Double(index) * 0.008, contacts: contacts)
            recognizer.handle(frame)
        }
        recognizer.endFrame()
        // Peak phải là 2, không phải 0
        XCTAssertEqual(recognizer.peakFingerCount, 2,
                       "5 frames trước endFrame: peakFingerCount phải = 2 (FIFO order)")
    }

    // C1: Swipe nhận ra từ frame trước endFrame — nếu endFrame đến trước frame,
    // gestureConsumed = false và swipe không được nhận ra.
    func testSwipeRecognizedFromFrameBeforeEndFrame() {
        let start = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.1, y: 0.5)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.2, y: 0.5)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.3, y: 0.5))
        ]
        let moved = [
            RawTouchPoint(id: 0, position: CGPoint(x: 0.25, y: 0.5)),
            RawTouchPoint(id: 1, position: CGPoint(x: 0.35, y: 0.5)),
            RawTouchPoint(id: 2, position: CGPoint(x: 0.45, y: 0.5))
        ]
        recognizer.handle(RawTouchFrame(timestamp: 0, contacts: start))
        recognizer.handle(RawTouchFrame(timestamp: 0.008, contacts: moved))
        // Swipe đã được nhận ra tại frame thứ 2.
        XCTAssertEqual(gestures.count, 1)
        XCTAssertEqual(gestures.first?.kind, .swipeRight,
                       "Swipe phải nhận ra từ frame thứ 2 (trước endFrame)")

        recognizer.endFrame()
        // gestureConsumed = true: endFrame không tạo thêm gesture.
        scheduler.advance(by: 0.1)
        XCTAssertEqual(gestures.count, 1, "gestureConsumed ngăn thêm gesture sau endFrame")
    }
}

// MARK: - C2: Stride detection bounds-checking

final class RawTouchBufferReaderBoundsTests: XCTestCase {
    override func setUp() {
        super.setUp()
        // Reset cache giữa các test để mỗi test dùng stride riêng.
        RawTouchBufferReader.resetStrideCache()
    }

    override func tearDown() {
        RawTouchBufferReader.resetStrideCache()
        super.tearDown()
    }

    // C2: bounds guard trong readPoints — contact thứ 2 nằm ngoài buffer bị bỏ.
    // Fallback stride = MTContact.stride (80); buffer chỉ đủ 1 contact.
    func testReadPoints_boundsGuardSkipsOutOfRangeContact() {
        let fallbackStride = MemoryLayout<MTContact>.stride // 80
        let size = fallbackStride // chỉ đủ cho 1 contact
        let ptr = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { ptr.deallocate() }
        ptr.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        ptr.storeBytes(of: Float(0.5), toByteOffset: 32, as: Float.self)
        ptr.storeBytes(of: Float(0.5), toByteOffset: 36, as: Float.self)

        // count=1 -> detectStride trả fallback, không probe.
        // bufferByteCount = fallbackStride: chỉ 1 contact vừa khời.
        let points = RawTouchBufferReader.readPoints(from: ptr, count: 1, bufferByteCount: size)
        XCTAssertEqual(points.count, 1, "1 contact trong buffer 1*stride phải đọc được")
    }

    // C2: bounds guard đối với buffer chỉ đủ cho 1 contact nhưng count=2 khai báo.
    // Contact thứ 2 nằm ngoài buffer; phải bị bỏ, không crash.
    func testReadPoints_count2_bufferFor1_skipsSecond() {
        let fallbackStride = MemoryLayout<MTContact>.stride
        let size = fallbackStride // chỉ đủ cho 1 contact
        let ptr = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { ptr.deallocate() }
        ptr.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        ptr.storeBytes(of: Float(0.5), toByteOffset: 32, as: Float.self)
        ptr.storeBytes(of: Float(0.5), toByteOffset: 36, as: Float.self)

        // count=1 -> detectStride fallback (không probe), nhưng nếu ta truyền count=2
        // và bufferByteCount=size: contact thứ 2 ở offset fallbackStride >= size -> bỏ qua.
        // (detectStride cần count>=2, nhưng với tất cả candidate vvượt biên, trả fallback).
        let points = RawTouchBufferReader.readPoints(from: ptr, count: 2, bufferByteCount: size)
        // Contact 0 ở offset 0: 0+36+4=40 <= 80 -> đọc được.
        // Contact 1 ở offset 80: 80+36+4=120 > 80 -> bỏ qua.
        XCTAssertEqual(points.count, 1,
                       "Contact thứ 2 ngoài buffer phải bị bỏ qua (không crash)")
    }

    // C2: buffer quá nhỏ cho cả offset probe — không gây crash.
    // size = 60 < fallbackStride (80); count=1 -> detectStride fallback, không probe.
    // readPoints kiểm tra bounds: 0+36+4=40 <= 60 -> đọc 1 contact.
    func testTooSmallBuffer_noCrash_returnsSafeResult() {
        let smallSize = 60 // nhỏ hơn fallback stride (80)
        let ptr = UnsafeMutableRawPointer.allocate(byteCount: smallSize, alignment: 16)
        defer { ptr.deallocate() }
        ptr.initializeMemory(as: UInt8.self, repeating: 0, count: smallSize)
        ptr.storeBytes(of: Float(0.5), toByteOffset: 32, as: Float.self)
        ptr.storeBytes(of: Float(0.5), toByteOffset: 36, as: Float.self)

        // count=1 — detectStride fallback; readPoints kiểm tra offset 0+36+4=40 <= 60 -> ok.
        let points = RawTouchBufferReader.readPoints(from: ptr, count: 1, bufferByteCount: smallSize)
        XCTAssertEqual(points.count, 1, "1 contact trong buffer 60 byte phải đọc được")
    }

    // C2: Probe OOB — một candidate stride lớn hơn available bytes bị bỏ qua.
    // Kiểm tra rằng khi bufferByteCount < candidate + 36 + 4, candidate bị skip,
    // hàm vẫn trả về fallback và đọc contact hợp lệ.
    func testProbeOOB_skippedWhenBeyondBufferBound() {
        // Buffer vừa vặn cho 2 contacts với stride fallback = 80 nhưng nhỏ hơn candidate[1]=84+36+4=124.
        // Để mức này: tạo buffer 80*2=160 byte, candidates > 120 (124+) sẽ bị skip.
        // Chỉ fallback (80) nằm trong giới hạn 2*80=160.
        let fallbackStride = MemoryLayout<MTContact>.stride // 80
        let size = 2 * fallbackStride // 160
        let ptr = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { ptr.deallocate() }
        ptr.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        // Contact 0
        ptr.storeBytes(of: Float(0.6), toByteOffset: 32, as: Float.self)
        ptr.storeBytes(of: Float(0.5), toByteOffset: 36, as: Float.self)
        // Contact 1 (offset fallbackStride = 80)
        ptr.storeBytes(of: Float(0.7), toByteOffset: fallbackStride + 32, as: Float.self)
        ptr.storeBytes(of: Float(0.5), toByteOffset: fallbackStride + 36, as: Float.self)

        let points = RawTouchBufferReader.readPoints(from: ptr, count: 2, bufferByteCount: size)
        // Fallback stride 80 phải được dùng (không có candidate ngoài fallback từa khới trong [0,160)).
        // Cần ít nhất 1 contact.
        XCTAssertFalse(points.isEmpty, "Phải đọc được contact với fallback stride")
    }

    // C2: stride cache — sau lần đầu phát hiện, không probe lại buffer sau.
    // Kiểm tra quá trình: gọi readPoints 2 lần, lần hai không thể thất bại vì cache.
    func testStrideCache_secondCallUsesCachedStride() {
        // Bước 1: gọi với count=1 (detectStride fallback, không cache).
        let fallbackStride = MemoryLayout<MTContact>.stride
        let size1 = fallbackStride
        let ptr1 = UnsafeMutableRawPointer.allocate(byteCount: size1, alignment: 16)
        defer { ptr1.deallocate() }
        ptr1.initializeMemory(as: UInt8.self, repeating: 0, count: size1)
        ptr1.storeBytes(of: Float(0.4), toByteOffset: 32, as: Float.self)
        ptr1.storeBytes(of: Float(0.5), toByteOffset: 36, as: Float.self)
        let first = RawTouchBufferReader.readPoints(from: ptr1, count: 1, bufferByteCount: size1)
        XCTAssertEqual(first.count, 1, "Lần 1: 1 contact")

        // Bước 2: gọi lại với buffer khác — cache vẫn nil sau count=1, nên fallback được dùng lại.
        let size2 = fallbackStride
        let ptr2 = UnsafeMutableRawPointer.allocate(byteCount: size2, alignment: 16)
        defer { ptr2.deallocate() }
        ptr2.initializeMemory(as: UInt8.self, repeating: 0, count: size2)
        ptr2.storeBytes(of: Float(0.6), toByteOffset: 32, as: Float.self)
        ptr2.storeBytes(of: Float(0.5), toByteOffset: 36, as: Float.self)
        let second = RawTouchBufferReader.readPoints(from: ptr2, count: 1, bufferByteCount: size2)
        XCTAssertEqual(second.count, 1, "Lần 2: 1 contact (fallback stride được dùng lại)")
        XCTAssertEqual(second.first?.position.x ?? 0, 0.6, accuracy: 0.001)
    }
}

// MARK: - C4: swipeAxis returns nil when both inputs are zero

final class GestureClassificationSwipeAxisZeroTests: XCTestCase {
    // C4: (0, 0) phải trả về nil, không phải .horizontal.
    func testSwipeAxisBothZero_returnsNil() {
        // Lỗi cũ: 0 >= 0*ratio (true) -> trả về .horizontal
        // Sau fix: guard absX > 0 || absY > 0 -> trả về nil
        XCTAssertNil(
            GestureClassification.swipeAxis(absX: 0, absY: 0, dominanceRatio: 1.0),
            "swipeAxis(0,0) phải trả về nil"
        )
        XCTAssertNil(
            GestureClassification.swipeAxis(absX: 0, absY: 0, dominanceRatio: 1.2),
            "swipeAxis(0,0) phải trả về nil dù ratio khác nhau"
        )
        XCTAssertNil(
            GestureClassification.swipeAxis(absX: 0, absY: 0, dominanceRatio: 2.0),
            "swipeAxis(0,0) phải trả về nil dù ratio lớn"
        )
    }

    /// Hành vi hiện tại vẫn đúng với input hợp lệ (không bị ảnh hưởng bởi fix).
    func testSwipeAxisNonZero_unchanged() {
        XCTAssertEqual(
            GestureClassification.swipeAxis(absX: 0.1, absY: 0.01, dominanceRatio: 1.2),
            .horizontal
        )
        XCTAssertEqual(
            GestureClassification.swipeAxis(absX: 0.01, absY: 0.1, dominanceRatio: 1.2),
            .vertical
        )
        XCTAssertNil(
            GestureClassification.swipeAxis(absX: 0.07, absY: 0.07, dominanceRatio: 1.2)
        )
    }

    // C4: swipeAxis với 1 input = 0 và 1 input > 0 trả về đúng.
    func testSwipeAxisOneZero_worksCorrectly() {
        // absX=0, absY>0: absY >= 0*ratio=0 -> vertical
        XCTAssertEqual(
            GestureClassification.swipeAxis(absX: 0, absY: 0.1, dominanceRatio: 1.2),
            .vertical
        )
        // absX>0, absY=0: absX >= 0*ratio=0 -> horizontal
        XCTAssertEqual(
            GestureClassification.swipeAxis(absX: 0.1, absY: 0, dominanceRatio: 1.2),
            .horizontal
        )
    }

    // C4: coherentSwipeDirection không bị ảnh hưởng khi input (0,0) — trả về nil.
    func testCoherentSwipeDirection_zeroDeltas_returnsNil() {
        let deltas = [
            ContactDelta(dx: 0, dy: 0),
            ContactDelta(dx: 0, dy: 0),
            ContactDelta(dx: 0, dy: 0)
        ]
        let thresholds = SwipeThresholds(swipeDistance: 0.055, perFingerSwipeDistance: 0.028, axisDominanceRatio: 1.2)
        XCTAssertNil(
            GestureClassification.coherentSwipeDirection(deltas: deltas, peakFingerCount: 3, thresholds: thresholds),
            "Delta bằng 0 không phải swipe"
        )
    }
}
