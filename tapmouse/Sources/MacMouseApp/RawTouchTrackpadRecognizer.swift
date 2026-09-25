import AppKit
import Darwin
import Foundation
import MacMouseCore

@MainActor
final class RawTouchTrackpadRecognizer {
    enum State: Equatable {
        case stopped
        case unavailable(String)
        case running

        var displayText: String {
            switch self {
            case .stopped:
                "Private raw touch: stopped"
            case let .unavailable(reason):
                "Private raw touch unavailable: \(reason)"
            case .running:
                "Private raw touch: running"
            }
        }
    }

    private nonisolated static let sharedStateLock = NSLock()
    private nonisolated(unsafe) weak static var _activeRecognizer: RawTouchTrackpadRecognizer?
    private nonisolated(unsafe) static var _activeFingerCount = 0
    private nonisolated(unsafe) static var _activePeakFingerCount = 0
    private nonisolated(unsafe) static var _activeCentroid: CGPoint?
    private nonisolated(unsafe) static var _activeGestureStartCentroid: CGPoint?
    private nonisolated(unsafe) static var _activeGestureSequenceID = 0

    nonisolated static var activeRecognizer: RawTouchTrackpadRecognizer? {
        get { sharedStateLock.lock(); defer { sharedStateLock.unlock() }; return _activeRecognizer }
        set { sharedStateLock.lock(); defer { sharedStateLock.unlock() }; _activeRecognizer = newValue }
    }

    nonisolated static var activeFingerCount: Int {
        get { sharedStateLock.lock(); defer { sharedStateLock.unlock() }; return _activeFingerCount }
        set { sharedStateLock.lock(); defer { sharedStateLock.unlock() }; _activeFingerCount = newValue }
    }

    nonisolated static var activePeakFingerCount: Int {
        get { sharedStateLock.lock(); defer { sharedStateLock.unlock() }; return _activePeakFingerCount }
        set { sharedStateLock.lock(); defer { sharedStateLock.unlock() }; _activePeakFingerCount = newValue }
    }

    nonisolated static var activeCentroid: CGPoint? {
        get { sharedStateLock.lock(); defer { sharedStateLock.unlock() }; return _activeCentroid }
        set { sharedStateLock.lock(); defer { sharedStateLock.unlock() }; _activeCentroid = newValue }
    }

    nonisolated static var activeGestureStartCentroid: CGPoint? {
        get { sharedStateLock.lock(); defer { sharedStateLock.unlock() }; return _activeGestureStartCentroid }
        set { sharedStateLock.lock(); defer { sharedStateLock.unlock() }; _activeGestureStartCentroid = newValue }
    }

    nonisolated static var activeGestureSequenceID: Int {
        get { sharedStateLock.lock(); defer { sharedStateLock.unlock() }; return _activeGestureSequenceID }
        set { sharedStateLock.lock(); defer { sharedStateLock.unlock() }; _activeGestureSequenceID = newValue }
    }

    private static let frameworkPath = TapMouseConstants.rawTouchFrameworkPath
    private let onGesture: @MainActor (TrackpadGestureID) -> Void
    private let hasDoubleTapMapping: (@MainActor (TrackpadFingerCount) -> Bool)?
    private var tuning: TrackpadTuningSettings = .default
    private var handle: UnsafeMutableRawPointer?
    private var deviceList: CFArray?
    private var devices: [MTDevice] = []
    private var deviceStop: MTDeviceStopFunction?
    private var unregisterCallback: MTUnregisterContactFrameCallbackFunction?
    private var pendingTapTasks: [TrackpadFingerCount: Task<Void, Never>] = [:]
    private var lastTapDates: [TrackpadFingerCount: Date] = [:]
    private var pendingEndTask: Task<Void, Never>?
    private var pendingLongPressTask: Task<Void, Never>?
    private var longPressFingerCount: TrackpadFingerCount?
    private var gestureSequenceID = 0
    private var touchBeganDate: Date?
    private var gestureConsumed = false
    private var gestureStartCentroid: CGPoint?
    private var movementBaselineDate: Date?
    private var peakFingerCount = 0
    private var startPositions: [Int32: CGPoint] = [:]
    private var previousPositions: [Int32: CGPoint] = [:]
    private var totalMovement: CGFloat = 0
    private var maxCentroidDelta: CGPoint = .zero
    private var maxCentroidDisplacement: CGFloat = 0
    private var maxFingerDisplacement: CGFloat = 0
    private var movementExceededTapSlop = false
    private var lastDirectSwipeGesture: TrackpadGestureID?
    private var lastDirectSwipeDate: Date?
    private(set) var currentFingerCount = 0
    private(set) var state: State = .stopped
    private var tapTimeout: TimeInterval {
        tuning.tapTimeout
    }

    private var holdDuration: TimeInterval {
        tuning.holdDuration
    }

    private var doubleTapWindow: TimeInterval {
        tuning.doubleTapWindow
    }

    private var touchEndDebounceMS: Int {
        tuning.touchEndDebounceMilliseconds
    }

    private var tapMovementThreshold: CGFloat {
        CGFloat(tuning.tapMovementThreshold)
    }

    private var rawSwipeDistanceThreshold: CGFloat {
        CGFloat(tuning.rawSwipeDistanceThreshold)
    }

    private var perFingerSwipeDistanceThreshold: CGFloat {
        CGFloat(tuning.perFingerSwipeDistanceThreshold)
    }

    private var rawSwipeAxisDominanceRatio: CGFloat {
        CGFloat(tuning.rawSwipeAxisDominanceRatio)
    }

    init(
        onGesture: @escaping @MainActor (TrackpadGestureID) -> Void,
        hasDoubleTapMapping: (@MainActor (TrackpadFingerCount) -> Bool)? = nil
    ) {
        self.onGesture = onGesture
        self.hasDoubleTapMapping = hasDoubleTapMapping
    }

    func updateTuning(_ tuning: TrackpadTuningSettings) {
        self.tuning = tuning
    }

    func start() {
        guard handle == nil else {
            state = .running
            Self.activeRecognizer = self
            tapMouseLog("Private raw touch already running with \(devices.count) device(s)")
            return
        }

        guard let loadedHandle = dlopen(Self.frameworkPath, RTLD_NOW) else {
            let reason = dlerror().map { String(cString: $0) } ?? "dlopen failed"
            state = .unavailable(reason)
            tapMouseLog(state.displayText)
            return
        }

        guard
            let createList: MTDeviceCreateListFunction = symbol("MTDeviceCreateList", in: loadedHandle),
            let createDefault: MTDeviceCreateDefaultFunction = symbol("MTDeviceCreateDefault", in: loadedHandle),
            let registerCallback: MTRegisterContactFrameCallbackFunction = symbol("MTRegisterContactFrameCallback", in: loadedHandle),
            let unregisterCallback: MTUnregisterContactFrameCallbackFunction = symbol("MTUnregisterContactFrameCallback", in: loadedHandle),
            let deviceStart: MTDeviceStartFunction = symbol("MTDeviceStart", in: loadedHandle),
            let deviceStop: MTDeviceStopFunction = symbol("MTDeviceStop", in: loadedHandle)
        else {
            dlclose(loadedHandle)
            state = .unavailable("required private multitouch symbols are missing")
            tapMouseLog(state.displayText)
            return
        }

        if let defaultDevice = createDefault() {
            devices = [defaultDevice]
            tapMouseLog("Private raw touch using default device")
        } else {
            let loadedDeviceList = createList().takeUnretainedValue()
            let count = CFArrayGetCount(loadedDeviceList)
            guard count > 0 else {
                dlclose(loadedHandle)
                state = .unavailable("no multitouch trackpad devices were found")
                tapMouseLog(state.displayText)
                return
            }
            deviceList = loadedDeviceList
            devices = (0 ..< count).compactMap { index in
                guard let value = CFArrayGetValueAtIndex(loadedDeviceList, index) else {
                    return nil
                }
                return MTDevice(mutating: value)
            }
        }

        for device in devices {
            registerCallback(device, rawTouchContactCallback)
            deviceStart(device, 0)
        }

        handle = loadedHandle
        self.unregisterCallback = unregisterCallback
        self.deviceStop = deviceStop
        Self.activeRecognizer = self
        state = .running
        tapMouseLog("Private raw touch running with \(devices.count) device(s)")
    }

    func stop() {
        for device in devices {
            unregisterCallback?(device, rawTouchContactCallback)
            deviceStop?(device, 0)
        }
        devices.removeAll()
        deviceList = nil
        unregisterCallback = nil
        deviceStop = nil

        if let handle {
            dlclose(handle)
        }
        handle = nil
        if Self.activeRecognizer === self {
            Self.activeRecognizer = nil
        }
        for task in pendingTapTasks.values {
            task.cancel()
        }
        pendingEndTask?.cancel()
        pendingEndTask = nil
        pendingLongPressTask?.cancel()
        pendingLongPressTask = nil
        longPressFingerCount = nil
        pendingTapTasks.removeAll()
        lastTapDates.removeAll()
        currentFingerCount = 0
        Self.activeFingerCount = 0
        Self.activePeakFingerCount = 0
        Self.activeCentroid = nil
        Self.activeGestureStartCentroid = nil
        Self.activeGestureSequenceID = 0
        resetGesture()
        state = .stopped
        tapMouseLog("Private raw touch stopped")
    }

    func handle(_ frame: RawTouchFrame) {
        pendingEndTask?.cancel()
        pendingEndTask = nil

        let contactCount = frame.contacts.count
        let previousFingerCount = currentFingerCount
        currentFingerCount = contactCount
        Self.activeFingerCount = contactCount

        if contactCount > 0, previousFingerCount == 0 {
            beginGesture(contactCount: contactCount)
        }

        let previousPeakFingerCount = peakFingerCount
        peakFingerCount = max(peakFingerCount, contactCount)
        Self.activePeakFingerCount = peakFingerCount
        if peakFingerCount != previousPeakFingerCount {
            scheduleLongPressIfNeeded()
        }

        if contactCount > previousFingerCount {
            resetMovementBaseline(with: frame)
        }
        trackMovement(in: frame)
    }

    func endFrame() {
        let previousFingerCount = currentFingerCount
        currentFingerCount = 0
        Self.activeFingerCount = 0
        guard previousFingerCount > 0 else {
            return
        }
        pendingEndTask?.cancel()
        let sequenceID = gestureSequenceID
        let debounceMS = touchEndDebounceMS
        pendingEndTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(debounceMS))
            await MainActor.run {
                guard let self,
                      self.currentFingerCount == 0,
                      self.gestureSequenceID == sequenceID
                else {
                    return
                }
                self.finishGesture()
            }
        }
    }

    private func finishGesture() {
        pendingEndTask = nil
        pendingLongPressTask?.cancel()
        pendingLongPressTask = nil
        fireTapIfNeeded()
        resetGesture()
    }

    func consumeCurrentGesture(reason: String) {
        guard !gestureConsumed else {
            return
        }
        gestureConsumed = true
        pendingLongPressTask?.cancel()
        pendingLongPressTask = nil
        tapMouseLog("Raw touch consumed current session: \(reason)")
    }

    func recentlyRecognizedDirectSwipe(_ gesture: TrackpadGestureID, within interval: TimeInterval) -> Bool {
        guard let lastDirectSwipeGesture,
              lastDirectSwipeGesture == gesture,
              let lastDirectSwipeDate
        else {
            return false
        }
        return Date().timeIntervalSince(lastDirectSwipeDate) <= interval
    }

    private func fireTapIfNeeded() {
        guard let touchBeganDate,
              peakFingerCount >= 1, peakFingerCount <= 4
        else {
            return
        }

        let duration = Date().timeIntervalSince(movementBaselineDate ?? touchBeganDate)
        guard duration <= tapTimeout, !gestureConsumed else {
            return
        }

        let movement = maxCentroidDisplacement
        guard !movementExceededTapSlop, movement <= tapMovementThreshold else {
            return
        }

        let fingerCount = TrackpadFingerCount(rawValue: peakFingerCount) ?? .three
        handleTap(fingerCount: fingerCount)
    }

    private func handleTap(fingerCount: TrackpadFingerCount) {
        let now = Date()
        if let lastTapDate = lastTapDates[fingerCount], now.timeIntervalSince(lastTapDate) <= doubleTapWindow {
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
        let delayMS = Int(doubleTapWindow * 1000)
        pendingTapTasks[fingerCount] = Task { [weak self, fingerCount, now] in
            try? await Task.sleep(for: .milliseconds(delayMS))
            await MainActor.run {
                guard let self, self.lastTapDates[fingerCount] == now else {
                    return
                }
                self.lastTapDates[fingerCount] = nil
                self.pendingTapTasks[fingerCount] = nil
                self.fireTap(fingerCount: fingerCount)
            }
        }
    }

    private func fireTap(fingerCount: TrackpadFingerCount, kind: TrackpadGestureKind = .tap) {
        let gesture = TrackpadGestureID(fingerCount: fingerCount, kind: kind)
        tapMouseLog("Raw touch recognized \(gesture.displayName)")
        onGesture(gesture)
    }

    private func scheduleLongPressIfNeeded() {
        pendingLongPressTask?.cancel()
        pendingLongPressTask = nil

        guard let fingerCount = TrackpadFingerCount(rawValue: peakFingerCount),
              fingerCount.rawValue >= 2,
              longPressFingerCount != fingerCount
        else {
            return
        }

        longPressFingerCount = fingerCount
        let delayMS = Int(holdDuration * 1000)
        pendingLongPressTask = Task { [weak self, fingerCount] in
            try? await Task.sleep(for: .milliseconds(delayMS))
            await MainActor.run {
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
    }

    private func specialPositionLongPressGesture(fingerCount: TrackpadFingerCount) -> TrackpadGestureID? {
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

    private func beginGesture(contactCount: Int) {
        touchBeganDate = Date()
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
        Self.activeGestureSequenceID = gestureSequenceID
    }

    private func resetGesture() {
        touchBeganDate = nil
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
        Self.activeCentroid = nil
        Self.activeGestureStartCentroid = nil
        Self.activeGestureSequenceID = gestureSequenceID
    }

    private func trackMovement(in frame: RawTouchFrame) {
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
        Self.activeCentroid = currentCentroid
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
        if movement > tapMovementThreshold, !movementExceededTapSlop {
            movementExceededTapSlop = true
            pendingLongPressTask?.cancel()
            pendingLongPressTask = nil
            tapMouseLog("Raw touch left tap zone: centroidMovement=\(String(format: "%.3f", movement)), fingerMovement=\(String(format: "%.3f", maxFingerDisplacement)), threshold=\(String(format: "%.3f", tapMovementThreshold)), peak=\(peakFingerCount)")
        }

        fireSpecialPositionSwipeIfNeeded(contacts: frame.contacts)
        fireEdgeSwipeIfNeeded(contacts: frame.contacts)
        fireCoherentSwipeIfNeeded(contacts: frame.contacts)
    }

    private func resetMovementBaseline(with frame: RawTouchFrame) {
        gestureStartCentroid = centroid(of: frame.contacts)
        Self.activeCentroid = gestureStartCentroid
        Self.activeGestureStartCentroid = gestureStartCentroid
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

    private func fireCoherentSwipeIfNeeded(contacts: [RawTouchPoint]) {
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
        tapMouseLog("Raw touch recognized \(gesture.displayName) while moving: centroidDistance=\(String(format: "%.3f", maxCentroidDisplacement)), fingerMovement=\(String(format: "%.3f", maxFingerDisplacement)), totalMovement=\(String(format: "%.3f", totalMovement))")
        onGesture(gesture)
    }

    private func fireEdgeSwipeIfNeeded(contacts: [RawTouchPoint]) {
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
        tapMouseLog("Raw touch recognized \(gesture.displayName) from edge: centroidDistance=\(String(format: "%.3f", maxCentroidDisplacement)), fingerMovement=\(String(format: "%.3f", maxFingerDisplacement))")
        onGesture(gesture)
    }

    private func fireSpecialPositionSwipeIfNeeded(contacts: [RawTouchPoint]) {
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
        tapMouseLog("Raw touch recognized \(gesture.displayName) scoped special swipe: dx=\(String(format: "%.3f", averageDelta.x)), dy=\(String(format: "%.3f", averageDelta.y))")
        onGesture(gesture)
    }
}

extension RawTouchTrackpadRecognizer {
    private func edgeSwipeGesture(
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

    private func coherentSwipeGesture(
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

    private func rawSwipeAxis(x: CGFloat, y: CGFloat) -> RawSwipeAxis? {
        if x >= y * rawSwipeAxisDominanceRatio {
            return .horizontal
        }
        if y >= x * rawSwipeAxisDominanceRatio {
            return .vertical
        }
        return nil
    }

    private func centroid(of contacts: [RawTouchPoint]) -> CGPoint {
        let total = contacts.reduce(CGPoint.zero) { partial, contact in
            CGPoint(x: partial.x + contact.position.x, y: partial.y + contact.position.y)
        }
        let count = CGFloat(max(contacts.count, 1))
        return CGPoint(x: total.x / count, y: total.y / count)
    }

    private func symbol<T>(_ name: String, in handle: UnsafeMutableRawPointer) -> T? {
        guard let pointer = dlsym(handle, name) else {
            return nil
        }
        return unsafeBitCast(pointer, to: T.self)
    }
}
