import Foundation
import TapMouseCore

func checkLeftEdgeForceGesturesArePrivateRawTouch() {
    let gestures = [
        TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop),
        TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceBottom),
        TrackpadGestureID(fingerCount: .one, kind: .topEdgeForceLeft),
        TrackpadGestureID(fingerCount: .one, kind: .topEdgeForceCenterLeft),
        TrackpadGestureID(fingerCount: .one, kind: .topEdgeForceRight),
        TrackpadGestureID(fingerCount: .one, kind: .bottomEdgeForceLeft),
        TrackpadGestureID(fingerCount: .one, kind: .bottomEdgeForceCenterLeft),
        TrackpadGestureID(fingerCount: .one, kind: .bottomEdgeForceRight)
    ]

    for gesture in gestures {
        precondition(TrackpadGestureCatalog.definitions(for: gesture.fingerCount).contains { $0.gesture == gesture })
        expectEqual(gesture.runtimeSupport(captureMode: .privateRawTouch), .privateRawTouch)
    }

    expectEqual(
        TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop).displayName,
        "1 Finger Left Edge Swipe Right Top"
    )
}

func checkSpecialPositionClassifierSplitsEdges() {
    let tuning = TrackpadTuningSettings(
        leftForceEdgeWidthPercent: 10,
        rightEdgeWidthPercent: 12,
        topEdgeHeightPercent: 15,
        bottomEdgeHeightPercent: 8
    )

    expectEqual(tuning.specialPositionKind(fingerCount: .one, x: 0.05, y: 0.9), .leftEdgeForceTop)
    expectEqual(tuning.specialPositionKind(fingerCount: .one, x: 0.95, y: 0.5), nil)
    expectEqual(tuning.specialPositionKind(fingerCount: .one, x: 0.20, y: 0.95), .topEdgeForceLeft)
    expectEqual(tuning.specialPositionKind(fingerCount: .one, x: 0.80, y: 0.03), .bottomEdgeForceRight)
    expectEqual(tuning.specialPositionKind(fingerCount: .two, x: 0.40, y: 0.95), nil)
    expectEqual(tuning.specialPositionKind(fingerCount: .two, x: 0.60, y: 0.03), nil)
    expectEqual(tuning.specialPositionKind(fingerCount: .three, x: 0.05, y: 0.9), nil)
}

func checkDefaultTrackpadGesturesExistWithMacOSPresets() {
    let settings = TrackpadSettings.default
    expectEqual(settings.captureMode, .privateRawTouch)
    expectEqual(settings.runtimeEnabled, true)
    expectEqual(settings.edgeWidthPercent, 25)
    expectEqual(TrackpadCaptureMode.allCases, [.privateRawTouch])

    for fingerCount in TrackpadFingerCount.allCases {
        let definitions = TrackpadGestureCatalog.definitions(for: fingerCount)
        precondition(!definitions.isEmpty)
        for definition in definitions {
            let mapping = settings.mapping(for: definition.gesture)
            precondition(mapping != nil)
            expectEqual(mapping?.enabled, false)
        }
    }

    expectEqual(
        settings.mapping(for: TrackpadGestureID(fingerCount: .three, kind: .swipeUp))?.effectiveAction,
        .catalogAction(actionId: "mission_control")
    )
    expectEqual(
        settings.mapping(for: TrackpadGestureID(fingerCount: .three, kind: .swipeLeft))?.effectiveAction,
        .catalogAction(actionId: "switch_space_left")
    )
    expectEqual(
        settings.mapping(for: TrackpadGestureID(fingerCount: .one, kind: .forceClick))?.effectiveAction,
        .catalogAction(actionId: "lookup")
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .one, kind: .tap).nativeDefault?.displayName,
        "macOS Tap to Click"
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .two, kind: .tap).nativeDefault?.displayName,
        "macOS Secondary Click"
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .four, kind: .swipeUp).nativeDefault?.action,
        .catalogAction(actionId: "mission_control")
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .three, kind: .tap).nativeDefault?.action,
        .catalogAction(actionId: "lookup")
    )
    checkTrackpadRuntimeSupportModes()
    expectEqual(settings.activeCount(for: .three), 0)
    expectEqual(settings.activeCount(for: .three, captureMode: .privateRawTouch), 0)
}

private func checkTrackpadRuntimeSupportModes() {
    checkTrackpadLowFingerRuntimeSupportModes()
    checkTrackpadMultiFingerRuntimeSupportModes()
}

private func checkTrackpadLowFingerRuntimeSupportModes() {
    expectEqual(
        TrackpadGestureID(fingerCount: .two, kind: .scrollDown).runtimeSupport(captureMode: .publicListener),
        .planned
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .two, kind: .scrollDown).runtimeSupport(captureMode: .privateRawTouch),
        .planned
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .two, kind: .swipeLeft).runtimeSupport(captureMode: .publicListener),
        .planned
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .two, kind: .swipeLeft).runtimeSupport(captureMode: .privateRawTouch),
        .planned
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .one, kind: .longPress).runtimeSupport(captureMode: .privateRawTouch),
        .planned
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .two, kind: .tap).runtimeSupport(captureMode: .privateRawTouch),
        .privateRawTouch
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .two, kind: .doubleTap).runtimeSupport(captureMode: .privateRawTouch),
        .privateRawTouch
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .two, kind: .longPress).runtimeSupport(captureMode: .privateRawTouch),
        .privateRawTouch
    )
}

private func checkTrackpadMultiFingerRuntimeSupportModes() {
    expectEqual(
        TrackpadGestureID(fingerCount: .three, kind: .swipeLeft).runtimeSupport(captureMode: .publicListener),
        .systemOwned
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .three, kind: .swipeLeft).runtimeSupport(captureMode: .privateRawTouch),
        .privateRawTouch
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .four, kind: .swipeRight).runtimeSupport(captureMode: .publicListener),
        .systemOwned
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .four, kind: .swipeRight).runtimeSupport(captureMode: .privateRawTouch),
        .privateRawTouch
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .three, kind: .tap).runtimeSupport(captureMode: .privateRawTouch),
        .privateRawTouch
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .three, kind: .longPress).runtimeSupport(captureMode: .privateRawTouch),
        .privateRawTouch
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .three, kind: .doubleTap).runtimeSupport(captureMode: .privateRawTouch),
        .planned
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .four, kind: .tap).runtimeSupport(captureMode: .privateRawTouch),
        .privateRawTouch
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .four, kind: .longPress).runtimeSupport(captureMode: .privateRawTouch),
        .privateRawTouch
    )
    expectEqual(
        TrackpadGestureID(fingerCount: .four, kind: .doubleTap).runtimeSupport(captureMode: .privateRawTouch),
        .planned
    )
}

func checkTrimmedTrackpadGesturesAreHidden() {
    let settings = TrackpadSettings.default
    let hiddenGestures = [
        TrackpadGestureID(fingerCount: .three, kind: .edgeSwipeRight),
        TrackpadGestureID(fingerCount: .four, kind: .edgeSwipeRight),
        TrackpadGestureID(fingerCount: .three, kind: .edgeSwipeLeft),
        TrackpadGestureID(fingerCount: .four, kind: .edgeSwipeLeft),
        TrackpadGestureID(fingerCount: .two, kind: .edgeSwipeRight),
        TrackpadGestureID(fingerCount: .two, kind: .edgeSwipeLeft),
        TrackpadGestureID(fingerCount: .two, kind: .edgeSwipeDown),
        TrackpadGestureID(fingerCount: .two, kind: .edgeSwipeUp),
        TrackpadGestureID(fingerCount: .one, kind: .rightEdgeForceTop),
        TrackpadGestureID(fingerCount: .one, kind: .rightEdgeForceMiddle),
        TrackpadGestureID(fingerCount: .one, kind: .rightEdgeForceBottom),
        TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceMiddle),
        TrackpadGestureID(fingerCount: .one, kind: .drag),
        TrackpadGestureID(fingerCount: .one, kind: .longPress),
        TrackpadGestureID(fingerCount: .three, kind: .doubleTap),
        TrackpadGestureID(fingerCount: .four, kind: .doubleTap),
        TrackpadGestureID(fingerCount: .three, kind: .drag),
        TrackpadGestureID(fingerCount: .four, kind: .drag),
        TrackpadGestureID(fingerCount: .two, kind: .drag)
    ]

    for gesture in hiddenGestures {
        precondition(!TrackpadGestureCatalog.definitions(for: gesture.fingerCount).contains { $0.gesture == gesture })
        expectEqual(settings.mapping(for: gesture), nil)
    }

    for kind in [TrackpadGestureKind.edgeSwipeLeft, .edgeSwipeRight, .edgeSwipeUp, .edgeSwipeDown] {
        precondition(TrackpadGestureCatalog.definitions(for: .one).contains {
            $0.gesture == TrackpadGestureID(fingerCount: .one, kind: kind)
        })
        precondition(!TrackpadGestureCatalog.basicDefinitions(for: .one).contains {
            $0.gesture == TrackpadGestureID(fingerCount: .one, kind: kind)
        })
    }
}

func checkLegacyPublicTrackpadCaptureModeMigratesToPrivateRawTouch() throws {
    let data = Data("""
    {
      "profileName": "Global",
      "mappings": [],
      "edgeWidthPercent": 10,
      "runtimeEnabled": true,
      "captureMode": "publicListener"
    }
    """.utf8)

    let settings = try JSONDecoder().decode(TrackpadSettings.self, from: data)
    expectEqual(settings.captureMode, .privateRawTouch)
    expectEqual(settings.edgeWidthPercent, 25)

    var mutable = TrackpadSettings(captureMode: .publicListener)
    expectEqual(mutable.captureMode, .privateRawTouch)
    mutable.setCaptureMode(.publicListener)
    expectEqual(mutable.captureMode, .privateRawTouch)
}

func checkNativeTrackpadGestureResetSemantics() {
    let gesture = TrackpadGestureID(fingerCount: .four, kind: .swipeUp)
    var settings = TrackpadSettings.default
    settings.upsertMapping(gesture: gesture, enabled: true, action: .catalogAction(actionId: "new_tab"))

    let customMapping = settings.mapping(for: gesture)
    expectEqual(customMapping?.suppressesNativeDefault, true)
    expectEqual(customMapping?.usesSystemDefault, false)

    settings.resetToSystemDefault(for: gesture)
    let resetMapping = settings.mapping(for: gesture)
    expectEqual(resetMapping?.enabled, false)
    expectEqual(resetMapping?.effectiveAction, .noAction)
    expectEqual(resetMapping?.usesSystemDefault, true)
    expectEqual(resetMapping?.suppressesNativeDefault, false)
}

func checkTrackpadGestureCanStoreCatalogAction() {
    var settings = TrackpadSettings.default
    let gesture = TrackpadGestureID(fingerCount: .three, kind: .swipeLeft)
    settings.upsertMapping(gesture: gesture, enabled: true, action: .catalogAction(actionId: "switch_space_left"))

    let mapping = settings.mapping(for: gesture)
    expectEqual(mapping?.enabled, true)
    expectEqual(mapping?.effectiveAction, .catalogAction(actionId: "switch_space_left"))
    expectEqual(settings.activeCount(for: .three), 1)
    expectEqual(settings.activeCount(for: .three, captureMode: .publicListener), 0)
    expectEqual(settings.activeCount(for: .three, captureMode: .privateRawTouch), 1)
}

func checkTrackpadRunnableCountsIncludePublicEventsInPrivateMode() {
    var settings = TrackpadSettings.default
    settings.upsertMapping(
        gesture: TrackpadGestureID(fingerCount: .two, kind: .tap),
        enabled: true,
        action: .catalogAction(actionId: "smart_zoom")
    )
    settings.upsertMapping(
        gesture: TrackpadGestureID(fingerCount: .three, kind: .tap),
        enabled: true,
        action: .catalogAction(actionId: "close_window")
    )

    expectEqual(settings.activeCount(for: .two, captureMode: .publicListener), 0)
    expectEqual(settings.activeCount(for: .two, captureMode: .privateRawTouch), 1)
    expectEqual(settings.activeCount(for: .three, captureMode: .publicListener), 0)
    expectEqual(settings.activeCount(for: .three, captureMode: .privateRawTouch), 1)
}

func checkScopedEdgeSpecialPositionsAreIndependent() {
    let rightOneFingerTop = TrackpadGestureID(
        fingerCount: .one,
        kind: .leftEdgeForceTop,
        edgeScope: .edgeSwipeRight
    )
    let rightTwoFingerTop = TrackpadGestureID(
        fingerCount: .two,
        kind: .leftEdgeForceTop,
        edgeScope: .edgeSwipeRight
    )
    let holdTwoFingerTop = TrackpadGestureID(
        fingerCount: .two,
        kind: .leftEdgeForceTop,
        edgeScope: .longPress
    )
    let holdOneFingerTop = TrackpadGestureID(
        fingerCount: .one,
        kind: .leftEdgeForceTop,
        edgeScope: .longPress
    )
    let downOneFingerTop = TrackpadGestureID(
        fingerCount: .one,
        kind: .leftEdgeForceTop,
        edgeScope: .edgeSwipeDown
    )

    precondition(rightOneFingerTop.id != rightTwoFingerTop.id)
    precondition(rightOneFingerTop.id != downOneFingerTop.id)
    expectEqual(rightOneFingerTop.canRun(captureMode: .privateRawTouch), true)
    expectEqual(rightOneFingerTop.canRun(captureMode: .publicListener), false)
    expectEqual(rightTwoFingerTop.canRun(captureMode: .privateRawTouch), false)
    expectEqual(holdOneFingerTop.canRun(captureMode: .privateRawTouch), false)
    expectEqual(holdTwoFingerTop.canRun(captureMode: .privateRawTouch), true)

    var settings = TrackpadSettings.default
    settings.upsertMapping(
        gesture: rightOneFingerTop,
        enabled: true,
        action: .catalogAction(actionId: "mission_control")
    )
    settings.upsertMapping(
        gesture: downOneFingerTop,
        enabled: true,
        action: .catalogAction(actionId: "show_desktop")
    )
    settings.upsertMapping(
        gesture: holdTwoFingerTop,
        enabled: true,
        action: .catalogAction(actionId: "smart_zoom")
    )

    expectEqual(
        settings.mapping(for: rightOneFingerTop)?.effectiveAction,
        .catalogAction(actionId: "mission_control")
    )
    expectEqual(
        settings.mapping(for: downOneFingerTop)?.effectiveAction,
        .catalogAction(actionId: "show_desktop")
    )
    expectEqual(
        settings.mapping(for: holdTwoFingerTop)?.effectiveAction,
        .catalogAction(actionId: "smart_zoom")
    )
    expectEqual(settings.mapping(for: rightTwoFingerTop), nil)
    expectEqual(settings.mapping(for: holdOneFingerTop), nil)
}

func runTrackpadChecks() throws {
    checkLeftEdgeForceGesturesArePrivateRawTouch()
    checkSpecialPositionClassifierSplitsEdges()
    checkDefaultTrackpadGesturesExistWithMacOSPresets()
    checkTrimmedTrackpadGesturesAreHidden()
    try checkLegacyPublicTrackpadCaptureModeMigratesToPrivateRawTouch()
    checkNativeTrackpadGestureResetSemantics()
    checkTrackpadGestureCanStoreCatalogAction()
    checkTrackpadRunnableCountsIncludePublicEventsInPrivateMode()
    checkScopedEdgeSpecialPositionsAreIndependent()
}
