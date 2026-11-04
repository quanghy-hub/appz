import AppKit
import Foundation
import TapMouseCore

@MainActor
final class TrackpadGestureController {
    private enum GestureEventSource {
        case publicEvent
        case rawTouch
    }

    private var settings: TrackpadSettings
    private let actionRunner: ActionRunner
    private var globalMonitors: [Any] = []
    private var localMonitors: [Any] = []
    private let nativeLookUpSuppressor = NativeLookUpSuppressor()
    private var rawTouchRecognizer: RawTouchTrackpadRecognizer!
    // Seam cho test: nếu set, thay thế rawTouchRecognizer.recentlyRecognizedDirectSwipe.
    // Production: nil (dùng recognizer thật).
    var recentRawSwipeOverride: (@MainActor (TrackpadGestureID) -> Bool)?

    private func makeRawTouchRecognizer() -> RawTouchTrackpadRecognizer {
        RawTouchTrackpadRecognizer(
            onGesture: { [weak self] gesture in
                self?.execute(gesture, source: .rawTouch)
            },
            hasDoubleTapMapping: { [weak self] fingerCount in
                let doubleTapGesture = TrackpadGestureID(fingerCount: fingerCount, kind: .doubleTap)
                return self?.settings.mapping(for: doubleTapGesture)?.isActive == true
            }
        )
    }

    private var lastFireDates: [TrackpadGestureID: Date] = [:]
    private var lastRawSwipeActionDate: Date?
    private var hasLoggedPublicSwipeFallback = false
    private var rawSwipeActionOneShotWindow: TimeInterval {
        settings.tuning.rawSwipeOneShotWindow
    }

    init(settings: TrackpadSettings, actionRunner: ActionRunner) {
        self.settings = settings
        self.actionRunner = actionRunner
        self.rawTouchRecognizer = makeRawTouchRecognizer()
    }

    func updateSettings(_ settings: TrackpadSettings) {
        let modeChanged = self.settings.captureMode != settings.captureMode
        let runtimeChanged = self.settings.runtimeEnabled != settings.runtimeEnabled
        self.settings = settings
        rawTouchRecognizer.updateTuning(settings.tuning)
        if modeChanged || runtimeChanged {
            configureRawTouchRecognizer()
        }
        configureNativeLookUpSuppressor()
    }

    func start() {
        guard globalMonitors.isEmpty, localMonitors.isEmpty else {
            return
        }

        addGlobalMonitor(for: .swipe, handler: handleSwipe)

        addLocalMonitor(for: .swipe, handler: handleSwipe)
        configureRawTouchRecognizer()
        configureNativeLookUpSuppressor()

        tapMouseLog(
            "Trackpad gesture controller started - captureMode=\(settings.captureMode.rawValue), runtimeEnabled=\(settings.runtimeEnabled ? 1 : 0)"
        )
    }

    func stop() {
        for monitor in globalMonitors {
            NSEvent.removeMonitor(monitor)
        }
        for monitor in localMonitors {
            NSEvent.removeMonitor(monitor)
        }
        globalMonitors.removeAll()
        localMonitors.removeAll()
        rawTouchRecognizer.stop()
        nativeLookUpSuppressor.stop()
    }

    func runtimeStatusText() -> String {
        switch settings.captureMode {
        case .publicListener:
            "Public listener: system swipe events only"
        case .privateRawTouch:
            rawTouchRecognizer.state.displayText
        }
    }

    private func configureRawTouchRecognizer() {
        guard settings.runtimeEnabled, settings.captureMode == .privateRawTouch else {
            rawTouchRecognizer.stop()
            return
        }
        rawTouchRecognizer.updateTuning(settings.tuning)
        rawTouchRecognizer.start()
    }

    private func configureNativeLookUpSuppressor() {
        let threeFingerTap = TrackpadGestureID(fingerCount: .three, kind: .tap)
        let shouldSuppress = settings.runtimeEnabled
            && settings.captureMode == .privateRawTouch
            && rawTouchRecognizer.state == .running
            && settings.mapping(for: threeFingerTap)?.isActive == true

        if shouldSuppress {
            nativeLookUpSuppressor.start()
        } else {
            nativeLookUpSuppressor.stop()
        }
    }

    private func addGlobalMonitor(for mask: NSEvent.EventTypeMask, handler: @escaping (NSEvent) -> Void) {
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { event in
            Task { @MainActor in
                handler(event)
            }
        }
        if let monitor {
            globalMonitors.append(monitor)
        }
    }

    private func addLocalMonitor(for mask: NSEvent.EventTypeMask, handler: @escaping (NSEvent) -> Void) {
        let monitor = NSEvent.addLocalMonitorForEvents(matching: mask) { event in
            Task { @MainActor in
                handler(event)
            }
            return event
        }
        if let monitor {
            localMonitors.append(monitor)
        }
    }

    private func handleSwipe(_ event: NSEvent) {
        guard settings.runtimeEnabled else {
            return
        }

        if settings.captureMode == .privateRawTouch, rawTouchRecognizer.state == .running {
            hasLoggedPublicSwipeFallback = false
            return
        }

        if settings.captureMode == .privateRawTouch, !hasLoggedPublicSwipeFallback {
            tapMouseLog("Private raw touch unavailable; using public swipe fallback for supported gestures")
            hasLoggedPublicSwipeFallback = true
        }

        let source: GestureEventSource = .publicEvent
        let fingerCount: TrackpadFingerCount
        if rawTouchRecognizer.currentFingerCount >= 3 {
            fingerCount = TrackpadFingerCount(rawValue: rawTouchRecognizer.currentFingerCount) ?? .three
        } else {
            let candidateFour: TrackpadGestureKind = (abs(event.deltaX) > abs(event.deltaY))
                ? (event.deltaX > 0 ? .swipeRight : .swipeLeft)
                : (event.deltaY > 0 ? .swipeUp : .swipeDown)
            let fourFingerID = TrackpadGestureID(fingerCount: .four, kind: candidateFour)
            fingerCount = settings.mapping(for: fourFingerID)?.isActive == true ? .four : .three
        }
        let absX = abs(event.deltaX)
        let absY = abs(event.deltaY)
        if absX > absY, absX >= 1 {
            executePublicSwipeCandidate(
                TrackpadGestureID(fingerCount: fingerCount, kind: event.deltaX > 0 ? .swipeRight : .swipeLeft),
                source: source
            )
        } else if absY >= 1 {
            executePublicSwipeCandidate(
                TrackpadGestureID(fingerCount: fingerCount, kind: event.deltaY > 0 ? .swipeUp : .swipeDown),
                source: source
            )
        }
    }

    // MARK: - Test seams (internal, không dùng trong production path)

    /// Chỉ dùng trong test: gọi executePublicSwipeCandidate với source .publicEvent
    /// để kiểm tra dedupe mà không cần trigger NSEvent monitor thật.
    func simulatePublicSwipe(_ gesture: TrackpadGestureID) {
        executePublicSwipeCandidate(gesture, source: .publicEvent)
    }

    /// Chỉ dùng trong test: gọi execute với source .rawTouch để kiểm tra mapping lookup và logic execute.
    func simulateRawTouchGesture(_ gesture: TrackpadGestureID) {
        execute(gesture, source: .rawTouch)
    }

    /// Chỉ dùng trong test: thiết lập trạng thái cho rawTouchRecognizer.
    func setRawTouchStateForTesting(_ state: RawTouchTrackpadRecognizer.State) {
        rawTouchRecognizer.state = state
    }

    /// Chỉ dùng trong test: kiểm tra hasDoubleTapMapping closure.
    func testHasDoubleTapMapping(_ fingerCount: TrackpadFingerCount) -> Bool {
        rawTouchRecognizer.hasDoubleTapMapping?(fingerCount) == true
    }

    private func executePublicSwipeCandidate(_ gesture: TrackpadGestureID, source: GestureEventSource) {
        // Khi raw touch recognizer đã nhận ra cùng direct swipe trong 0.8s, bỏ qua sự kiện
        // public (NSEvent .swipe) trùng lặp. Chỉ áp dụng cho nguồn .publicEvent: swipe do chính
        // raw touch phát ra không được tự dedupe với chính nó.
        let isRecentRawSwipe = source == .publicEvent
            && (recentRawSwipeOverride?(gesture)
                ?? rawTouchRecognizer.recentlyRecognizedDirectSwipe(gesture, within: 0.8))
        if isRecentRawSwipe {
            tapMouseLog("Trackpad swipe \(gesture.displayName) ignored: already recognized by raw touch")
            return
        }
        execute(gesture, source: source)
    }

    private func execute(_ gesture: TrackpadGestureID, source: GestureEventSource) {
        let support = gesture.runtimeSupport(captureMode: settings.captureMode)
        guard captureModeCanExecuteGesture(source, support: support) else {
            if settings.captureMode == .publicListener {
                tapMouseLog("Trackpad gesture \(gesture.displayName) blocked: not supported in publicListener mode (support=\(support.rawValue))")
            }
            return
        }

        if source == .rawTouch, rawTouchRecognizer.state != .running {
            return
        }

        if source == .rawTouch, isSwipeLike(gesture.kind) {
            let now = Date()
            if let lastRawSwipeActionDate,
               now.timeIntervalSince(lastRawSwipeActionDate) < rawSwipeActionOneShotWindow
            {
                tapMouseLog("Trackpad swipe \(gesture.displayName) ignored: one-shot guard")
                return
            }
        }

        guard let mapping = settings.mapping(for: gesture),
              mapping.isActive,
              let action = mapping.effectiveAction,
              isCooldownSatisfied(for: mapping)
        else {
            tapMouseLog(
                "Trackpad gesture \(gesture.displayName) arrived but no active mapping (enabled=\(settings.mapping(for: gesture)?.enabled == true ? 1 : 0))"
            )
            return
        }

        tapMouseLog("Executing trackpad gesture: \(gesture.displayName)")
        lastFireDates[gesture] = Date()
        if source == .rawTouch, isSwipeLike(gesture.kind) {
            lastRawSwipeActionDate = Date()
        }
        actionRunner.run(action)
    }

    private func isSwipeLike(_ kind: TrackpadGestureKind) -> Bool {
        switch kind.category {
        case .swipe, .edge:
            true
        default:
            false
        }
    }

    private func captureModeCanExecuteGesture(_ source: GestureEventSource, support: TrackpadRuntimeSupport) -> Bool {
        switch settings.captureMode {
        case .publicListener:
            source == .publicEvent && support.canRunWithPublicListener
        case .privateRawTouch:
            switch source {
            case .publicEvent:
                support.canRunWithPublicListener
            case .rawTouch:
                support == .privateRawTouch
            }
        }
    }

    private func isCooldownSatisfied(for mapping: TrackpadGestureMapping) -> Bool {
        guard let lastFireDate = lastFireDates[mapping.gesture] else {
            return true
        }

        let elapsedMS = Date().timeIntervalSince(lastFireDate) * 1000
        return elapsedMS >= Double(mapping.advanced.cooldownMS)
    }
}
