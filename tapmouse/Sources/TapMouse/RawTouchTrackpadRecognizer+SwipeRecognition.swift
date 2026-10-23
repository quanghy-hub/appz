import AppKit
import CoreGraphics
import Darwin
import Foundation
import TapMouseCore

// MARK: - Swipe Recognition (edge, coherent, special-position)

extension RawTouchTrackpadRecognizer {
    func fireCoherentSwipeIfNeeded(contacts: [RawTouchPoint]) {
        guard !gestureConsumed,
              peakFingerCount >= 3,
              peakFingerCount <= 4,
              contacts.count == peakFingerCount,
              let fingerCount = TrackpadFingerCount(rawValue: peakFingerCount),
              let gesture = coherentSwipeGesture(fingerCount: fingerCount, contacts: contacts)
        else {
            return
        }

        gestureConsumed = true
        lastDirectSwipeGesture = gesture
        lastDirectSwipeDate = Date()
        pendingLongPressTask?.cancel()
        pendingLongPressTask = nil
        tapMouseLog(
            "Raw touch recognized \(gesture.displayName) while moving: centroidDistance=\(String(format: "%.3f", maxCentroidDisplacement)), fingerMovement=\(String(format: "%.3f", maxFingerDisplacement)), totalMovement=\(String(format: "%.3f", totalMovement))"
        )
        onGesture(gesture)
    }

    func fireEdgeSwipeIfNeeded(contacts: [RawTouchPoint]) {
        guard !gestureConsumed,
              peakFingerCount == 1,
              contacts.count == peakFingerCount,
              let gesture = edgeSwipeGesture(fingerCount: .one, contacts: contacts)
        else {
            return
        }

        gestureConsumed = true
        lastDirectSwipeGesture = gesture
        lastDirectSwipeDate = Date()
        pendingLongPressTask?.cancel()
        pendingLongPressTask = nil
        tapMouseLog(
            "Raw touch recognized \(gesture.displayName) from edge: centroidDistance=\(String(format: "%.3f", maxCentroidDisplacement)), fingerMovement=\(String(format: "%.3f", maxFingerDisplacement))"
        )
        onGesture(gesture)
    }

    func fireSpecialPositionSwipeIfNeeded(contacts: [RawTouchPoint]) {
        guard !gestureConsumed,
              peakFingerCount == 1,
              contacts.count == peakFingerCount,
              let start = gestureStartCentroid,
              let startKind = tuning.specialPositionKind(
                  fingerCount: .one,
                  x: Double(start.x),
                  y: Double(start.y)
              )
        else {
            return
        }

        let deltas = contacts.compactMap { contact -> CGPoint? in
            guard let start = startPositions[contact.id] else {
                return nil
            }
            return CGPoint(
                x: contact.position.x - start.x,
                y: contact.position.y - start.y
            )
        }
        guard deltas.count == contacts.count else {
            return
        }

        let average = deltas.reduce(CGPoint.zero) { partial, delta in
            CGPoint(x: partial.x + delta.x, y: partial.y + delta.y)
        }
        let count = CGFloat(max(deltas.count, 1))
        let averageDelta = CGPoint(x: average.x / count, y: average.y / count)
        let absX = abs(averageDelta.x)
        let absY = abs(averageDelta.y)
        guard max(absX, absY) >= rawSwipeDistanceThreshold,
              let axis = rawSwipeAxis(x: absX, y: absY)
        else {
            return
        }

        let edgeScope: TrackpadGestureKind = switch axis {
        case .horizontal:
            averageDelta.x > 0 ? .edgeSwipeRight : .edgeSwipeLeft
        case .vertical:
            averageDelta.y > 0 ? .edgeSwipeUp : .edgeSwipeDown
        }

        let gesture = TrackpadGestureID(fingerCount: .one, kind: startKind, edgeScope: edgeScope)
        gestureConsumed = true
        pendingLongPressTask?.cancel()
        pendingLongPressTask = nil
        tapMouseLog(
            "Raw touch recognized \(gesture.displayName) scoped special swipe: dx=\(String(format: "%.3f", averageDelta.x)), dy=\(String(format: "%.3f", averageDelta.y))"
        )
        onGesture(gesture)
    }

    func edgeSwipeGesture(
        fingerCount: TrackpadFingerCount,
        contacts: [RawTouchPoint]
    ) -> TrackpadGestureID? {
        let deltas = contacts.compactMap { contact -> CGPoint? in
            guard let start = startPositions[contact.id] else {
                return nil
            }
            return CGPoint(
                x: contact.position.x - start.x,
                y: contact.position.y - start.y
            )
        }
        guard deltas.count == contacts.count,
              let start = gestureStartCentroid
        else {
            return nil
        }

        let average = deltas.reduce(CGPoint.zero) { partial, delta in
            CGPoint(x: partial.x + delta.x, y: partial.y + delta.y)
        }
        let count = CGFloat(max(deltas.count, 1))
        let averageDelta = CGPoint(x: average.x / count, y: average.y / count)
        let absX = abs(averageDelta.x)
        let absY = abs(averageDelta.y)
        guard max(absX, absY) >= rawSwipeDistanceThreshold,
              let axis = rawSwipeAxis(x: absX, y: absY)
        else {
            return nil
        }

        switch axis {
        case .horizontal where averageDelta.x > 0:
            guard start.x <= CGFloat(tuning.leftForceEdgeWidthPercent) / 100.0 else {
                return nil
            }
            return TrackpadGestureID(fingerCount: fingerCount, kind: .edgeSwipeRight)
        case .horizontal:
            guard start.x >= 1.0 - CGFloat(tuning.rightEdgeWidthPercent) / 100.0 else {
                return nil
            }
            return TrackpadGestureID(fingerCount: fingerCount, kind: .edgeSwipeLeft)
        case .vertical where averageDelta.y > 0:
            guard start.y <= CGFloat(tuning.bottomEdgeHeightPercent) / 100.0 else {
                return nil
            }
            return TrackpadGestureID(fingerCount: fingerCount, kind: .edgeSwipeUp)
        case .vertical:
            guard start.y >= 1.0 - CGFloat(tuning.topEdgeHeightPercent) / 100.0 else {
                return nil
            }
            return TrackpadGestureID(fingerCount: fingerCount, kind: .edgeSwipeDown)
        }
    }

    func coherentSwipeGesture(
        fingerCount: TrackpadFingerCount,
        contacts: [RawTouchPoint]
    ) -> TrackpadGestureID? {
        let deltas = contacts.compactMap { contact -> CGPoint? in
            guard let start = startPositions[contact.id] else {
                return nil
            }
            return CGPoint(
                x: contact.position.x - start.x,
                y: contact.position.y - start.y
            )
        }
        guard deltas.count >= max(2, peakFingerCount - 1) else {
            return nil
        }

        let average = deltas.reduce(CGPoint.zero) { partial, delta in
            CGPoint(x: partial.x + delta.x, y: partial.y + delta.y)
        }
        let count = CGFloat(max(deltas.count, 1))
        let averageDelta = CGPoint(x: average.x / count, y: average.y / count)
        let absX = abs(averageDelta.x)
        let absY = abs(averageDelta.y)
        guard max(absX, absY) >= rawSwipeDistanceThreshold,
              let axis = rawSwipeAxis(x: absX, y: absY)
        else {
            return nil
        }

        switch axis {
        case .horizontal:
            let sign: CGFloat = averageDelta.x >= 0 ? 1 : -1
            guard deltas.allSatisfy({ sign * $0.x >= perFingerSwipeDistanceThreshold }) else {
                return nil
            }
            return TrackpadGestureID(
                fingerCount: fingerCount,
                kind: averageDelta.x > 0 ? .swipeRight : .swipeLeft
            )
        case .vertical:
            let sign: CGFloat = averageDelta.y >= 0 ? 1 : -1
            guard deltas.allSatisfy({ sign * $0.y >= perFingerSwipeDistanceThreshold }) else {
                return nil
            }
            return TrackpadGestureID(
                fingerCount: fingerCount,
                kind: averageDelta.y > 0 ? .swipeUp : .swipeDown
            )
        }
    }

    func rawSwipeAxis(x: CGFloat, y: CGFloat) -> RawSwipeAxis? {
        if x >= y * rawSwipeAxisDominanceRatio {
            return .horizontal
        }
        if y >= x * rawSwipeAxisDominanceRatio {
            return .vertical
        }
        return nil
    }

    func centroid(of contacts: [RawTouchPoint]) -> CGPoint {
        let total = contacts.reduce(CGPoint.zero) { partial, contact in
            CGPoint(x: partial.x + contact.position.x, y: partial.y + contact.position.y)
        }
        let count = CGFloat(max(contacts.count, 1))
        return CGPoint(x: total.x / count, y: total.y / count)
    }

    func symbol<T>(_ name: String, in handle: UnsafeMutableRawPointer) -> T? {
        guard let pointer = dlsym(handle, name) else {
            return nil
        }
        return unsafeBitCast(pointer, to: T.self)
    }
}
