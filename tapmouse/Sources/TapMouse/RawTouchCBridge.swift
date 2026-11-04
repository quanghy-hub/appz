import AppKit
import Darwin
import Foundation
import TapMouseCore

typealias MTDevice = UnsafeMutableRawPointer
typealias MTContactCallback = @convention(c) (MTDevice?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
typealias MTDeviceCreateListFunction = @convention(c) () -> Unmanaged<CFArray>
typealias MTDeviceCreateDefaultFunction = @convention(c) () -> MTDevice?
typealias MTRegisterContactFrameCallbackFunction = @convention(c) (MTDevice, MTContactCallback) -> Void
typealias MTUnregisterContactFrameCallbackFunction = @convention(c) (MTDevice, MTContactCallback) -> Void
typealias MTDeviceStartFunction = @convention(c) (MTDevice, Int32) -> Void
typealias MTDeviceStopFunction = @convention(c) (MTDevice, Int32) -> Void

struct MTContact {
    var frame: Int32
    var timestamp: Double
    var identifier: Int32
    var state: Int32
    var unknown1: Int32
    var unknown2: Int32
    var normalizedPosition: MTPoint
    var size: MTPoint
    var unknown3: Int32
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var unknown4: MTPoint
    var unknown5: MTPoint
}

struct MTPoint {
    var x: Float
    var y: Float
}

struct RawTouchPoint {
    var id: Int32
    var position: CGPoint
}

enum RawTouchBufferReader {
    private static let offsetFingerID = 24
    private static let offsetNormX = 32
    private static let offsetNormY = 36
    private static let commonStrides = [MemoryLayout<MTContact>.stride, 84, 88, 92, 96, 104, 112, 120, 128]

    /// Stride đã phát hiện được cache lại để tránh probe lại mỗi frame.
    /// Key = số byte/contact (stride); đồng bộ không cần thiết vì callback
    /// chạy trên serial thread của MultitouchSupport framework.
    private nonisolated(unsafe) static var cachedStride: Int?

    static func readPoints(from raw: UnsafeMutableRawPointer, count: Int, bufferByteCount: Int? = nil) -> [RawTouchPoint] {
        // Chỉ giới hạn khi biết kích thước buffer thật (test dựng tay); callback của driver không cho biết nên không đoán.
        let available = bufferByteCount ?? Int.max
        let stride = detectStride(raw: raw, count: count, available: available)
        var points: [RawTouchPoint] = []
        points.reserveCapacity(count)

        for index in 0 ..< count {
            let offset = index * stride
            // Kiểm tra ràng buộc trước khi đọc.
            guard offset + offsetNormY + MemoryLayout<Float>.size <= available else {
                break
            }
            let x = raw.load(fromByteOffset: offset + offsetNormX, as: Float.self)
            let y = raw.load(fromByteOffset: offset + offsetNormY, as: Float.self)
            guard isPlausibleCoordinate(x), isPlausibleCoordinate(y) else {
                continue
            }
            points.append(RawTouchPoint(
                id: raw.load(fromByteOffset: offset + offsetFingerID, as: Int32.self),
                position: CGPoint(x: CGFloat(x), y: CGFloat(y))
            ))
        }

        return points
    }

    private static func detectStride(raw: UnsafeMutableRawPointer, count: Int, available: Int) -> Int {
        // Trả về stride đã cache nếu có.
        if let cached = cachedStride {
            return cached
        }

        let fallback = MemoryLayout<MTContact>.stride
        guard count >= 2 else {
            return fallback
        }

        let firstFrame = raw.load(fromByteOffset: 0, as: Int32.self)
        for candidate in commonStrides {
            // Đảm bảo probe không vượt ra ngoài vùng bộ nhớ.
            let probeEnd = candidate + offsetNormY + MemoryLayout<Float>.size
            guard probeEnd <= available else {
                continue
            }

            let secondFrame = raw.load(fromByteOffset: candidate, as: Int32.self)
            guard secondFrame == firstFrame else {
                continue
            }

            let x = raw.load(fromByteOffset: candidate + offsetNormX, as: Float.self)
            let y = raw.load(fromByteOffset: candidate + offsetNormY, as: Float.self)
            if isPlausibleCoordinate(x), isPlausibleCoordinate(y) {
                cachedStride = candidate
                return candidate
            }
        }

        return fallback
    }

    /// Chỉ dùng trong test để reset cache giữa các test case.
    static func resetStrideCache() {
        cachedStride = nil
    }

    private static func isPlausibleCoordinate(_ value: Float) -> Bool {
        value.isFinite && value >= -0.05 && value <= 1.5
    }
}

let rawTouchContactCallback: MTContactCallback = { _, contacts, count, timestamp, _ in
    guard let contacts, count > 0 else {
        // Publish activeFingerCount = 0 đồng bộ trước khi dispatch,
        // để CGEventTap (chạy trên main thread) đọc được giá trị mới ngay.
        RawTouchTrackpadRecognizer.activeFingerCount = 0
        // DispatchQueue.main.async đảm bảo FIFO: endFrame không thể vượt lên trước frame trước.
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                RawTouchTrackpadRecognizer.activeRecognizer?.endFrame()
            }
        }
        return 0
    }

    let points = RawTouchBufferReader.readPoints(from: contacts, count: Int(count))
    guard !points.isEmpty else {
        // Không parse được toạ độ: cũng reset count.
        RawTouchTrackpadRecognizer.activeFingerCount = 0
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                RawTouchTrackpadRecognizer.activeRecognizer?.endFrame()
            }
        }
        return 0
    }

    // Publish số ngón tay mới đồng bộ qua lock — CGEventTap có thể đọc ngay
    // trước khi block chạy trên MainActor.
    RawTouchTrackpadRecognizer.activeFingerCount = points.count

    let frame = RawTouchFrame(
        timestamp: timestamp,
        contacts: points
    )

    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            RawTouchTrackpadRecognizer.activeRecognizer?.handle(frame)
        }
    }
    return 0
}

struct RawTouchFrame {
    var timestamp: Double
    var contacts: [RawTouchPoint]
}

enum RawSwipeAxis {
    case horizontal
    case vertical
}
