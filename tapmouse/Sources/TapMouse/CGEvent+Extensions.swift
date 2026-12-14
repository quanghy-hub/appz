import ApplicationServices
import Foundation
import TapMouseCore

private let kTapMouseIOHIDEventFieldScrollX: UInt32 = (6 << 16) | 0
private let kTapMouseIOHIDEventFieldScrollY: UInt32 = (6 << 16) | 1

/// Hàm này trả về CFTypeRef? với convention CF "Copy" (+1 owned).
/// Swift ARC tự động release kết quả — không có leak IOHIDEventRef.
/// (Reviewer đã hỏi về leak: không cần thay đổi code, ARC xử lý đúng.)
@_silgen_name("CGEventCopyIOHIDEvent")
private func TapMouseCGEventCopyIOHIDEvent(_ event: CGEvent) -> CFTypeRef?

@_silgen_name("IOHIDEventGetFloatValue")
private func TapMouseIOHIDEventGetFloatValue(_ event: CFTypeRef, _ field: UInt32) -> Double

@_silgen_name("IOHIDEventSetFloatValue")
private func TapMouseIOHIDEventSetFloatValue(_ event: CFTypeRef, _ field: UInt32, _ value: Double)

extension CGEvent {
    var isDiscreteMouseWheelScroll: Bool {
        getIntegerValueField(.scrollWheelEventScrollPhase) == 0
            && getIntegerValueField(.scrollWheelEventMomentumPhase) == 0
            && getIntegerValueField(.scrollWheelEventIsContinuous) == 0
    }

    func applyVerticalScrollSettings(_ settings: MouseScrollSettings, hidY knownHIDY: Double? = nil) {
        guard settings.verticalScrollMode != .macOSAccelerated else {
            return
        }

        let direction = verticalScrollDirection(hidY: knownHIDY)
        guard direction != 0 else {
            return
        }

        switch settings.verticalScrollMode {
        case .macOSAccelerated:
            return
        case .lineSteps:
            let lines = Int64(MouseScrollSettings.clampedLineCount(settings.verticalScrollLines))
            setIntegerValueField(.scrollWheelEventDeltaAxis1, value: direction * lines)
            setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: 0)
            setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0)
            setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
            setIOHIDScrollYIfChanged(0, known: knownHIDY)
        case .pixelSteps:
            let pixels = Double(MouseScrollSettings.clampedPixelCount(settings.verticalScrollPixels))
            setIntegerValueField(.scrollWheelEventDeltaAxis1, value: direction)
            setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: Double(direction) * pixels)
            setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(direction) * pixels)
            setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            setIOHIDScrollYIfChanged(Double(direction) * pixels, known: knownHIDY)
        }
    }

    func reverseMouseWheelVerticalDirection(hidY knownHIDY: Double? = nil) {
        let deltaY = getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let fixedY = getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let pointY = getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        let hidY = knownHIDY ?? ioHIDScrollY

        setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -normalizedIntegerDelta(deltaY, fixedY, pointY, hidY))
        setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -fixedY)
        setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: -pointY)
        setIOHIDScrollYIfChanged(-hidY, known: hidY)
    }

    /// #35: only touch the IOHID event when the value actually changes.
    private func setIOHIDScrollYIfChanged(_ newValue: Double, known: Double?) {
        let current = known ?? ioHIDScrollY
        guard newValue != current else { return }
        ioHIDScrollY = newValue
    }

    func verticalScrollDirection(hidY knownHIDY: Double? = nil) -> Int64 {
        let integerDelta = getIntegerValueField(.scrollWheelEventDeltaAxis1)
        if integerDelta != 0 {
            return integerDelta > 0 ? 1 : -1
        }

        let pointDelta = getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        if pointDelta != 0 {
            return pointDelta > 0 ? 1 : -1
        }

        let fixedDelta = getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        if fixedDelta != 0 {
            return fixedDelta > 0 ? 1 : -1
        }

        let hidDelta = knownHIDY ?? ioHIDScrollY
        return hidDelta == 0 ? 0 : (hidDelta > 0 ? 1 : -1)
    }

    private func normalizedIntegerDelta(_ integer: Int64, _ values: Double...) -> Int64 {
        if integer != 0 {
            return integer
        }

        guard let nonZeroValue = values.first(where: { $0 != 0 }) else {
            return 0
        }
        return nonZeroValue > 0 ? 1 : -1
    }

    var ioHIDScrollX: Double {
        get {
            guard let ioHidEvent = TapMouseCGEventCopyIOHIDEvent(self) else {
                return 0
            }
            return TapMouseIOHIDEventGetFloatValue(ioHidEvent, kTapMouseIOHIDEventFieldScrollX)
        }
        set {
            guard let ioHidEvent = TapMouseCGEventCopyIOHIDEvent(self) else {
                return
            }
            TapMouseIOHIDEventSetFloatValue(ioHidEvent, kTapMouseIOHIDEventFieldScrollX, newValue)
        }
    }

    var ioHIDScrollY: Double {
        get {
            guard let ioHidEvent = TapMouseCGEventCopyIOHIDEvent(self) else {
                return 0
            }
            return TapMouseIOHIDEventGetFloatValue(ioHidEvent, kTapMouseIOHIDEventFieldScrollY)
        }
        set {
            guard let ioHidEvent = TapMouseCGEventCopyIOHIDEvent(self) else {
                return
            }
            TapMouseIOHIDEventSetFloatValue(ioHidEvent, kTapMouseIOHIDEventFieldScrollY, newValue)
        }
    }
}
