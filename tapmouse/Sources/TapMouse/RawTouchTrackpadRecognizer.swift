import AppKit
import Darwin
import Foundation
import TapMouseCore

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
    let onGesture: @MainActor (TrackpadGestureID) -> Void
    let hasDoubleTapMapping: (@MainActor (TrackpadFingerCount) -> Bool)?
    var tuning: TrackpadTuningSettings = .default
    var handle: UnsafeMutableRawPointer?
    var deviceList: CFArray?
    var devices: [MTDevice] = []
    var deviceStop: MTDeviceStopFunction?
    var unregisterCallback: MTUnregisterContactFrameCallbackFunction?
    var pendingTapTasks: [TrackpadFingerCount: ScheduledTask] = [:]
    var lastTapDates: [TrackpadFingerCount: Date] = [:]
    var pendingEndTask: ScheduledTask?
    var pendingLongPressTask: ScheduledTask?
    let scheduler: Scheduler
    var longPressFingerCount: TrackpadFingerCount?
    var gestureSequenceID = 0
    var touchBeganDate: Date?
    // Thời điểm ngón tay rời trackpad (ghi ngước khi endFrame chạy, trước debounce sleep).
    // fireTapIfNeeded() dùng nó để đo thời gian chạm chính xác, không bị inflate bởi debounce.
    var touchEndDate: Date?
    var gestureConsumed = false
    var gestureStartCentroid: CGPoint?
    var movementBaselineDate: Date?
    var peakFingerCount = 0
    var startPositions: [Int32: CGPoint] = [:]
    var previousPositions: [Int32: CGPoint] = [:]
    var totalMovement: CGFloat = 0
    var maxCentroidDelta: CGPoint = .zero
    var maxCentroidDisplacement: CGFloat = 0
    var maxFingerDisplacement: CGFloat = 0
    var movementExceededTapSlop = false
    var lastDirectSwipeGesture: TrackpadGestureID?
    var lastDirectSwipeDate: Date?
    private(set) var currentFingerCount = 0
    var state: State = .stopped
    var tapTimeout: TimeInterval {
        tuning.tapTimeout
    }

    var holdDuration: TimeInterval {
        tuning.holdDuration
    }

    var doubleTapWindow: TimeInterval {
        tuning.doubleTapWindow
    }

    var touchEndDebounceMS: Int {
        tuning.touchEndDebounceMilliseconds
    }

    var tapMovementThreshold: CGFloat {
        CGFloat(tuning.tapMovementThreshold)
    }

    var rawSwipeDistanceThreshold: CGFloat {
        CGFloat(tuning.rawSwipeDistanceThreshold)
    }

    var perFingerSwipeDistanceThreshold: CGFloat {
        CGFloat(tuning.perFingerSwipeDistanceThreshold)
    }

    var rawSwipeAxisDominanceRatio: CGFloat {
        CGFloat(tuning.rawSwipeAxisDominanceRatio)
    }

    init(
        onGesture: @escaping @MainActor (TrackpadGestureID) -> Void,
        hasDoubleTapMapping: (@MainActor (TrackpadFingerCount) -> Bool)? = nil,
        scheduler: Scheduler = MainQueueScheduler.shared
    ) {
        self.onGesture = onGesture
        self.hasDoubleTapMapping = hasDoubleTapMapping
        self.scheduler = scheduler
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
            // MTDeviceCreateList theo quy tắc Create: trả về +1 retain; dùng takeRetainedValue()
            // để ARC quản lý đúng (takeUnretainedValue() để lọt +1 không giải phóng được).
            let loadedDeviceList = createList().takeRetainedValue()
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
        // Ghi thời điểm ngón tay rời trackpad trước khi ngủ debounce.
        // fireTapIfNeeded() sẽ dùng giá trị này, không bị inflate bởi touchEndDebounceMS.
        touchEndDate = Date()
        pendingEndTask?.cancel()
        let sequenceID = gestureSequenceID
        let debounceSeconds = Double(touchEndDebounceMS) / 1000.0
        pendingEndTask = scheduler.schedule(after: debounceSeconds) { [weak self] in
            guard let self,
                  self.currentFingerCount == 0,
                  self.gestureSequenceID == sequenceID
            else {
                return
            }
            self.finishGesture()
        }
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
}
