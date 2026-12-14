import AppKit
import CoreGraphics
import Foundation
import TapMouseCore

// MARK: - Movement Tracking & Long Press

extension RawTouchTrackpadRecognizer {
    func resetMovementBaseline(with frame: RawTouchFrame) {
        gestureStartCentroid = centroid(of: frame.contacts)
        movementBaselineDate = Date()
        startPositions.removeAll()
        for contact in frame.contacts {
            startPositions[contact.id] = contact.position
        }
        previousPositions = startPositions
        totalMovement = 0
        maxCentroidDelta = .zero
        maxCentroidDisplacement = 0
        maxFingerDisplacement = 0
    }

    func trackMovement(in frame: RawTouchFrame) {
        guard !frame.contacts.isEmpty else {
            previousPositions.removeAll()
            return
        }

        guard frame.contacts.count >= peakFingerCount else {
            previousPositions.removeAll()
            for contact in frame.contacts {
                previousPositions[contact.id] = contact.position
            }
            return
        }

        if gestureStartCentroid == nil {
            gestureStartCentroid = centroid(of: frame.contacts)
            movementBaselineDate = Date()
        }

        let currentCentroid = centroid(of: frame.contacts)
        if let gestureStartCentroid {
            let delta = CGPoint(x: currentCentroid.x - gestureStartCentroid.x, y: currentCentroid.y - gestureStartCentroid.y)
            let displacement = max(abs(delta.x), abs(delta.y))
            if displacement > maxCentroidDisplacement {
                maxCentroidDisplacement = displacement
                maxCentroidDelta = delta
            }
        }

        var nextPositions: [Int32: CGPoint] = [:]
        for contact in frame.contacts {
            let id = contact.id
            let point = contact.position
            nextPositions[id] = point
            if startPositions[id] == nil {
                startPositions[id] = point
            }
            if let start = startPositions[id] {
                maxFingerDisplacement = max(
                    maxFingerDisplacement,
                    max(abs(point.x - start.x), abs(point.y - start.y))
                )
            }
            if let previous = previousPositions[id] {
                let dx = point.x - previous.x
                let dy = point.y - previous.y
                totalMovement += max(abs(dx), abs(dy))
            }
        }
        previousPositions = nextPositions

        let movement = maxCentroidDisplacement
        if movement > CGFloat(tuning.tapMovementThreshold), !movementExceededTapSlop {
            movementExceededTapSlop = true
            pendingLongPressTask?.cancel()
            pendingLongPressTask = nil
            tapMouseLog(
                "Raw touch left tap zone: centroidMovement=\(String(format: "%.3f", movement)), fingerMovement=\(String(format: "%.3f", maxFingerDisplacement)), threshold=\(String(format: "%.3f", CGFloat(tuning.tapMovementThreshold))), peak=\(peakFingerCount)"
            )
        }

        // #26/#37: deltas computed once per frame (double-buffered previousPositions
        // already swapped above), shared by all three swipe recognizers.
        let sharedAverageDelta = averageDelta(contacts: frame.contacts)
        let sharedDeltas = contactDeltas(contacts: frame.contacts)
        fireSpecialPositionSwipeIfNeeded(contacts: frame.contacts, averageDelta: sharedAverageDelta)
        fireEdgeSwipeIfNeeded(contacts: frame.contacts, averageDelta: sharedAverageDelta)
        fireCoherentSwipeIfNeeded(contacts: frame.contacts, deltas: sharedDeltas)
    }

    func scheduleLongPressIfNeeded() {
        pendingLongPressTask?.cancel()
        pendingLongPressTask = nil

        guard let fingerCount = TrackpadFingerCount(rawValue: peakFingerCount),
              fingerCount.rawValue >= 2,
              longPressFingerCount != fingerCount
        else {
            return
        }

        longPressFingerCount = fingerCount
        let delaySeconds = tuning.holdDuration
        pendingLongPressTask = scheduler.schedule(after: delaySeconds) { [weak self, fingerCount] in
            guard let self,
                  self.currentFingerCount > 0,
                  !self.gestureConsumed,
                  !self.movementExceededTapSlop,
                  self.longPressFingerCount == fingerCount
            else {
                return
            }

            self.gestureConsumed = true
            self.pendingLongPressTask = nil
            if let specialGesture = self.specialPositionLongPressGesture(fingerCount: fingerCount) {
                tapMouseLog("Raw touch recognized \(specialGesture.displayName) scoped special hold")
                self.onGesture(specialGesture)
            } else {
                self.fireTap(fingerCount: fingerCount, kind: .longPress)
            }
        }
    }

    func specialPositionLongPressGesture(fingerCount: TrackpadFingerCount) -> TrackpadGestureID? {
        guard fingerCount == .two,
              let start = gestureStartCentroid,
              let startKind = tuning.specialPositionKind(
                  fingerCount: .one,
                  x: Double(start.x),
                  y: Double(start.y)
              )
        else {
            return nil
        }

        return TrackpadGestureID(fingerCount: fingerCount, kind: startKind, edgeScope: .longPress)
    }
}
