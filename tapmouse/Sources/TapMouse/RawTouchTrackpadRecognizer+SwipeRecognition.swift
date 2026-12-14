import AppKit
import CoreGraphics
import Darwin
import Foundation
import TapMouseCore

// MARK: - Swipe Recognition (edge, coherent, special-position)

extension RawTouchTrackpadRecognizer {
    /// #26: average contact delta computed once per frame.
    func averageDelta(contacts: [RawTouchPoint]) -> CGPoint? {
        var total = CGPoint.zero
        for contact in contacts {
            guard let start = startPositions[contact.id] else { return nil }
            total.x += contact.position.x - start.x
            total.y += contact.position.y - start.y
        }
        guard !contacts.isEmpty else { return nil }
        let count = CGFloat(contacts.count)
        return CGPoint(x: total.x / count, y: total.y / count)
    }

    func contactDeltas(contacts: [RawTouchPoint]) -> [ContactDelta] {
        contacts.compactMap { contact -> ContactDelta? in
            guard let start = startPositions[contact.id] else { return nil }
            return ContactDelta(dx: Double(contact.position.x - start.x), dy: Double(contact.position.y - start.y))
        }
    }

    func fireCoherentSwipeIfNeeded(contacts: [RawTouchPoint], deltas: [ContactDelta]) {
        guard !gestureConsumed,
              peakFingerCount >= 3,
              peakFingerCount <= 4,
              contacts.count == peakFingerCount,
              let fingerCount = TrackpadFingerCount(rawValue: peakFingerCount),
              let gesture = coherentSwipeGesture(fingerCount: fingerCount, deltas: deltas)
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

    func fireEdgeSwipeIfNeeded(contacts: [RawTouchPoint], averageDelta: CGPoint?) {
        guard !gestureConsumed,
              peakFingerCount == 1,
              contacts.count == peakFingerCount,
              let gesture = edgeSwipeGesture(fingerCount: .one, contacts: contacts, averageDelta: averageDelta)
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

    func fireSpecialPositionSwipeIfNeeded(contacts: [RawTouchPoint], averageDelta: CGPoint?) {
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

        guard let averageDelta else { return }
        let absX = abs(averageDelta.x)
        let absY = abs(averageDelta.y)
        guard max(absX, absY) >= CGFloat(tuning.rawSwipeDistanceThreshold),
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
        contacts: [RawTouchPoint],
        averageDelta: CGPoint?
    ) -> TrackpadGestureID? {
        guard let averageDelta, let start = gestureStartCentroid else { return nil }
        let absX = abs(averageDelta.x)
        let absY = abs(averageDelta.y)
        guard max(absX, absY) >= CGFloat(tuning.rawSwipeDistanceThreshold),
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
        deltas: [ContactDelta]
    ) -> TrackpadGestureID? {
        let thresholds = SwipeThresholds(
            swipeDistance: CGFloat(tuning.rawSwipeDistanceThreshold),
            perFingerSwipeDistance: CGFloat(tuning.perFingerSwipeDistanceThreshold),
            axisDominanceRatio: CGFloat(tuning.rawSwipeAxisDominanceRatio)
        )
        guard let direction = GestureClassification.coherentSwipeDirection(
            deltas: deltas,
            peakFingerCount: peakFingerCount,
            thresholds: thresholds
        ) else {
            return nil
        }
        switch direction {
        case .left: return TrackpadGestureID(fingerCount: fingerCount, kind: .swipeLeft)
        case .right: return TrackpadGestureID(fingerCount: fingerCount, kind: .swipeRight)
        case .up: return TrackpadGestureID(fingerCount: fingerCount, kind: .swipeUp)
        case .down: return TrackpadGestureID(fingerCount: fingerCount, kind: .swipeDown)
        }
    }

    func rawSwipeAxis(x: CGFloat, y: CGFloat) -> RawSwipeAxis? {
        switch GestureClassification.swipeAxis(
            absX: Double(x),
            absY: Double(y),
            dominanceRatio: CGFloat(tuning.rawSwipeAxisDominanceRatio)
        ) {
        case .horizontal: .horizontal
        case .vertical: .vertical
        case nil: nil
        }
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
