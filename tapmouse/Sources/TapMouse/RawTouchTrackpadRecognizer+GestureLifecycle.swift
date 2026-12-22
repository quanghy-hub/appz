import AppKit
import CoreGraphics
import Foundation
import TapMouseCore

// MARK: - Gesture Lifecycle (begin, finish, tap recognition)

extension RawTouchTrackpadRecognizer {
    func beginGesture(contactCount: Int) {
        touchBeganDate = Date()
        touchEndDate = nil
        gestureConsumed = false
        peakFingerCount = contactCount
        gestureStartCentroid = nil
        movementBaselineDate = nil
        startPositions.removeAll()
        previousPositions.removeAll()
        totalMovement = 0
        maxCentroidDelta = .zero
        maxCentroidDisplacement = 0
        maxFingerDisplacement = 0
        movementExceededTapSlop = false
        gestureSequenceID += 1
        Self.activePeakFingerCount = peakFingerCount
    }

    func resetGesture() {
        touchBeganDate = nil
        touchEndDate = nil
        gestureConsumed = false
        gestureStartCentroid = nil
        movementBaselineDate = nil
        peakFingerCount = 0
        pendingEndTask?.cancel()
        pendingEndTask = nil
        pendingLongPressTask?.cancel()
        pendingLongPressTask = nil
        longPressFingerCount = nil
        startPositions.removeAll()
        previousPositions.removeAll()
        totalMovement = 0
        maxCentroidDelta = .zero
        maxCentroidDisplacement = 0
        maxFingerDisplacement = 0
        movementExceededTapSlop = false
        gestureSequenceID += 1
        Self.activeFingerCount = 0
        Self.activePeakFingerCount = 0
    }

    func finishGesture() {
        pendingEndTask = nil
        pendingLongPressTask?.cancel()
        pendingLongPressTask = nil
        fireTapIfNeeded()
        resetGesture()
    }

    func fireTapIfNeeded() {
        guard let touchBeganDate,
              peakFingerCount >= 1, peakFingerCount <= 4
        else {
            return
        }

        // Dùng touchEndDate (thời điểm ngón tay rời, trước debounce) thay vì Date() để
        // khủ thời gian chạm không bị inflate bởi tuning.touchEndDebounceMilliseconds.
        let referenceDate = touchEndDate ?? movementBaselineDate ?? touchBeganDate
        let duration = referenceDate.timeIntervalSince(movementBaselineDate ?? touchBeganDate)
        guard GestureClassification.isTap(
            duration: duration,
            tapTimeout: tuning.tapTimeout,
            movementExceededSlop: movementExceededTapSlop,
            limits: TapMovementLimits(
                maxDisplacement: Double(maxCentroidDisplacement),
                movementThreshold: Double(CGFloat(tuning.tapMovementThreshold))
            ),
            gestureConsumed: gestureConsumed
        ) else {
            return
        }

        let fingerCount = TrackpadFingerCount(rawValue: peakFingerCount) ?? .three
        handleTap(fingerCount: fingerCount)
    }

    func handleTap(fingerCount: TrackpadFingerCount) {
        let now = Date()
        if let lastTapDate = lastTapDates[fingerCount], now.timeIntervalSince(lastTapDate) <= tuning.doubleTapWindow {
            pendingTapTasks[fingerCount]?.cancel()
            pendingTapTasks[fingerCount] = nil
            lastTapDates[fingerCount] = nil
            fireTap(fingerCount: fingerCount, kind: .doubleTap)
            return
        }

        let isDoubleTapMapped = hasDoubleTapMapping?(fingerCount) ?? true
        if !isDoubleTapMapped {
            lastTapDates[fingerCount] = nil
            fireTap(fingerCount: fingerCount)
            return
        }

        lastTapDates[fingerCount] = now
        pendingTapTasks[fingerCount]?.cancel()
        let delaySeconds = tuning.doubleTapWindow
        pendingTapTasks[fingerCount] = scheduler.schedule(after: delaySeconds) { [weak self, fingerCount, now] in
            guard let self, self.lastTapDates[fingerCount] == now else {
                return
            }
            self.lastTapDates[fingerCount] = nil
            self.pendingTapTasks[fingerCount] = nil
            self.fireTap(fingerCount: fingerCount)
        }
    }

    func fireTap(fingerCount: TrackpadFingerCount, kind: TrackpadGestureKind = .tap) {
        let gesture = TrackpadGestureID(fingerCount: fingerCount, kind: kind)
        tapMouseLog("Raw touch recognized \(gesture.displayName)")
        onGesture(gesture)
    }
}
