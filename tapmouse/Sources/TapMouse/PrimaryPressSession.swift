import CoreGraphics
import Foundation
import TapMouseCore

// #49: moved from EventTapController.swift (single home with session lifecycle).

enum PrimaryPressSessionState: Equatable {
    case pending
    case hold
    case clickPending
    case secondClick
    case consumedByCombo
    case closed
}

final class PrimaryPressSession {
    let button: MouseButton
    var nativeDownEvent: CGEvent
    let createdAt = Date()
    var lastActivity = Date()
    var nativeUpEvent: CGEvent?
    var t1WorkItem: (any ScheduledTask)?
    var t2WorkItem: (any ScheduledTask)?
    var longHoldWorkItem: (any ScheduledTask)?
    var watchdogWorkItem: (any ScheduledTask)?
    var didDrag = false
    var dragForwarded = false
    var longHoldFired = false
    private(set) var state: PrimaryPressSessionState = .pending

    init(button: MouseButton, downEvent: CGEvent) {
        self.button = button
        nativeDownEvent = downEvent
    }

    func transition(to newState: PrimaryPressSessionState) {
        guard state != .closed else { return }
        state = newState
    }

    func cancelAllTimers() {
        t1WorkItem?.cancel()
        t1WorkItem = nil
        t2WorkItem?.cancel()
        t2WorkItem = nil
        longHoldWorkItem?.cancel()
        longHoldWorkItem = nil
        watchdogWorkItem?.cancel()
        watchdogWorkItem = nil
    }
}

