import Foundation
import TapMouseCore

func checkDefaultHoldComboSettingsAreSafe() {
    let settings = HoldComboSettings.default

    precondition(settings.layer(for: .button3)?.enabled == true)
    precondition(settings.layer(for: .button4)?.enabled == true)
    precondition(settings.layer(for: .left)?.enabled == false)
    precondition(settings.layer(for: .right)?.enabled == false)
    precondition(settings.layer(for: .middle)?.enabled == false)
    precondition(settings.blockOriginalSecondaryInput == true)
    precondition(settings.layers.flatMap(\.secondaryMappings).allSatisfy { $0.shortcut == nil })
    precondition(!ActionCatalog.primaryButtons.contains(.left))
}

func checkLeftButtonCannotBecomeComboPrimary() throws {
    var settings = HoldComboSettings.default
    settings.setLayerEnabled(true, for: .left)
    precondition(settings.layer(for: .left)?.enabled == false)

    let data = Data("""
    {
      "layers": [
        { "primaryButton": 0, "enabled": true, "secondaryMappings": [] }
      ]
    }
    """.utf8)
    let decoded = try JSONDecoder().decode(HoldComboSettings.self, from: data)
    precondition(decoded.layer(for: .left)?.enabled == false)
}

func checkDefaultButtonActionsAreAvailableButUnassigned() {
    let settings = ButtonActionSettings.default

    precondition(settings.timing.doubleClickWindowMS == 320)
    precondition(settings.timing.minimumDoubleClickIntervalMS == 80)
    precondition(settings.timing.longHoldDelayMS == 500)
    for button in MouseButton.allCases {
        let profile = settings.profile(for: button)
        precondition(profile != nil)
        for trigger in ButtonTrigger.allCases {
            let mapping = profile?.mapping(for: trigger)
            precondition(mapping != nil)
            precondition(mapping?.enabled == false)
            precondition(mapping?.shortcut == nil)
            precondition(mapping?.action == nil)
        }
    }
}

func checkDefaultMouseScrollDoesNotInvertWheel() {
    let config = AppConfig.default
    precondition(config.mouseScroll.invertWheelDirection == false)
    precondition(config.mouseScroll.verticalScrollMode == .macOSAccelerated)
    precondition(config.mouseScroll.verticalScrollLines == 3)
    precondition(config.mouseScroll.verticalScrollPixels == 48)
    precondition(config.mouseScroll.horizontalActionPixels == 32)
    precondition(config.mouseScroll.horizontalScrollMode == .pixelSteps)
    precondition(config.mouseScroll.horizontalScrollLines == 3)
    precondition(config.mouseScroll.horizontalScrollPixels == 32)
}

func checkLookupCatalogActionIsExecutable() {
    let action = UserAction.catalogAction(actionId: "lookup")
    precondition(action.shortcut()?.modifiers == [.command, .control])
    precondition(action.shortcut()?.keyCode == 2)
    precondition(action.displayString().contains("Cmd + Ctrl + D"))
}

func checkSystemRescueShortcutsAreAvailable() {
    let forceQuit = UserAction.catalogAction(actionId: "force_quit_apps")
    precondition(forceQuit.shortcut()?.modifiers == [.command, .option])
    precondition(forceQuit.shortcut()?.keyCode == 53)
    precondition(forceQuit.displayString().contains("Cmd + Option + Esc"))

    let screenshots = UserAction.catalogAction(actionId: "screenshot_options")
    precondition(screenshots.shortcut()?.modifiers == [.command, .shift])
    precondition(screenshots.shortcut()?.keyCode == 23)
    precondition(screenshots.displayString().contains("Cmd + Shift + 5"))

    let accessibility = UserAction.catalogAction(actionId: "accessibility_shortcuts")
    precondition(accessibility.shortcut()?.modifiers == [.command, .option])
    precondition(accessibility.shortcut()?.keyCode == 96)
    precondition(accessibility.displayString().contains("Cmd + Option + F5"))
}

func checkArrowNavigationShortcutsIncludeFunction() throws {
    let arrowActionIDs = [
        "mission_control": "Ctrl + Fn + Up",
        "app_expose": "Ctrl + Fn + Down",
        "switch_space_left": "Ctrl + Fn + Left",
        "switch_space_right": "Ctrl + Fn + Right",
        "scroll_top": "Cmd + Fn + Up",
        "scroll_bottom": "Cmd + Fn + Down"
    ]

    for (actionID, displayString) in arrowActionIDs {
        let shortcut = ActionLibrary.definition(id: actionID)?.defaultShortcut
        precondition(shortcut?.modifiers.contains(.function) == true)
        precondition(shortcut?.displayString == displayString)
    }

    let legacyData = Data("""
    {
      "modifiers": ["control"],
      "keyCode": 126,
      "keyLabel": "Up"
    }
    """.utf8)
    let legacyShortcut = try JSONDecoder().decode(KeyboardShortcut.self, from: legacyData)
    precondition(legacyShortcut.modifiers == [.control, .function])
    precondition(legacyShortcut.displayString == "Ctrl + Fn + Up")

    let recordedShortcut = KeyboardShortcut(modifiers: [.control], keyCode: 123, keyLabel: "Left")
    precondition(recordedShortcut.modifiers == [.control, .function])
    precondition(recordedShortcut.displayString == "Ctrl + Fn + Left")
}

func checkWindowArrangeAndResizeActionsAreAvailable() {
    let actionIDs = [
        "window_left_half",
        "window_right_half",
        "window_top_half",
        "window_bottom_half",
        "window_maximize",
        "window_center",
        "window_resize_larger",
        "window_resize_smaller"
    ]

    for actionID in actionIDs {
        let definition = ActionLibrary.definition(id: actionID)
        precondition(definition?.category == .windowControl)
        precondition(definition?.kind == .systemControl)
        precondition(UserAction.catalogAction(actionId: actionID).isExecutable == true)
    }
}

func checkFeelTuningRoundTrips() throws {
    let config = AppConfig(
        buttonActions: ButtonActionSettings(
            timing: ButtonActionTiming(
                doubleClickWindowMS: 280,
                minimumDoubleClickIntervalMS: 90,
                longHoldDelayMS: 650
            )
        ),
        trackpad: TrackpadSettings(
            tuning: TrackpadTuningSettings(
                tapTimeoutMS: 450,
                holdDurationMS: 620,
                touchEndDebounceMS: 95,
                tapMovementThresholdPermille: 82,
                rawSwipeDistancePermille: 48,
                perFingerSwipeDistancePermille: 24,
                rawSwipeAxisDominancePercent: 115,
                rawSwipeOneShotWindowMS: 220,
                doubleTapWindowMS: 300,
                leftForceEdgeWidthPercent: 12,
                rightEdgeWidthPercent: 13,
                topEdgeHeightPercent: 14,
                bottomEdgeHeightPercent: 15
            )
        )
    )

    let data = try JSONEncoder().encode(config)
    let decoded = try JSONDecoder().decode(AppConfig.self, from: data)

    precondition(decoded.buttonActions.timing.doubleClickWindowMS == 280)
    precondition(decoded.buttonActions.timing.minimumDoubleClickIntervalMS == 90)
    precondition(decoded.buttonActions.timing.longHoldDelayMS == 650)
    precondition(decoded.trackpad.tuning.tapTimeoutMS == 450)
    precondition(decoded.trackpad.tuning.holdDurationMS == 620)
    precondition(decoded.trackpad.tuning.holdDuration == 0.62)
    precondition(decoded.trackpad.tuning.touchEndDebounceMS == 95)
    precondition(decoded.trackpad.tuning.tapMovementThresholdPermille == 82)
    precondition(decoded.trackpad.tuning.rawSwipeDistancePermille == 48)
    precondition(decoded.trackpad.tuning.perFingerSwipeDistancePermille == 24)
    precondition(decoded.trackpad.tuning.rawSwipeAxisDominancePercent == 115)
    precondition(decoded.trackpad.tuning.rawSwipeOneShotWindowMS == 220)
    precondition(decoded.trackpad.tuning.doubleTapWindowMS == 300)
    precondition(decoded.trackpad.tuning.leftForceEdgeWidthPercent == 12)
    precondition(decoded.trackpad.tuning.rightEdgeWidthPercent == 13)
    precondition(decoded.trackpad.tuning.topEdgeHeightPercent == 14)
    precondition(decoded.trackpad.tuning.bottomEdgeHeightPercent == 15)
}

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
        precondition(gesture.runtimeSupport(captureMode: .privateRawTouch) == .privateRawTouch)
    }

    precondition(TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop).displayName == "1 Finger Left Edge Swipe Right Top")
}

func checkSpecialPositionClassifierSplitsEdges() {
    let tuning = TrackpadTuningSettings(
        leftForceEdgeWidthPercent: 10,
        rightEdgeWidthPercent: 12,
        topEdgeHeightPercent: 15,
        bottomEdgeHeightPercent: 8
    )

    precondition(tuning.specialPositionKind(fingerCount: .one, x: 0.05, y: 0.9) == .leftEdgeForceTop)
    precondition(tuning.specialPositionKind(fingerCount: .one, x: 0.95, y: 0.5) == nil)
    precondition(tuning.specialPositionKind(fingerCount: .one, x: 0.20, y: 0.95) == .topEdgeForceLeft)
    precondition(tuning.specialPositionKind(fingerCount: .one, x: 0.80, y: 0.03) == .bottomEdgeForceRight)
    precondition(tuning.specialPositionKind(fingerCount: .two, x: 0.40, y: 0.95) == nil)
    precondition(tuning.specialPositionKind(fingerCount: .two, x: 0.60, y: 0.03) == nil)
    precondition(tuning.specialPositionKind(fingerCount: .three, x: 0.05, y: 0.9) == nil)
}

func checkMouseScrollSettingRoundTrips() throws {
    let config = AppConfig(
        mouseScroll: MouseScrollSettings(
            invertWheelDirection: true,
            verticalScrollMode: .pixelSteps,
            verticalScrollLines: 5,
            verticalScrollPixels: 72,
            horizontalScrollMode: .lineSteps,
            horizontalScrollLines: 7,
            horizontalScrollPixels: 24
        )
    )
    let data = try JSONEncoder().encode(config)
    let decoded = try JSONDecoder().decode(AppConfig.self, from: data)
    precondition(decoded.mouseScroll.invertWheelDirection == true)
    precondition(decoded.mouseScroll.verticalScrollMode == .pixelSteps)
    precondition(decoded.mouseScroll.verticalScrollLines == 5)
    precondition(decoded.mouseScroll.verticalScrollPixels == 72)
    precondition(decoded.mouseScroll.horizontalActionPixels == 24)
    precondition(decoded.mouseScroll.horizontalScrollMode == .lineSteps)
    precondition(decoded.mouseScroll.horizontalScrollLines == 7)
    precondition(decoded.mouseScroll.horizontalScrollPixels == 24)
}

func checkLegacyMouseScrollSettingsUseDefaults() throws {
    let data = Data("""
    {
      "mouseScroll": { "invertWheelDirection": true }
    }
    """.utf8)

    let config = try JSONDecoder().decode(AppConfig.self, from: data)
    precondition(config.mouseScroll.invertWheelDirection == true)
    precondition(config.mouseScroll.verticalScrollMode == .macOSAccelerated)
    precondition(config.mouseScroll.verticalScrollLines == 3)
    precondition(config.mouseScroll.verticalScrollPixels == 48)
    precondition(config.mouseScroll.horizontalActionPixels == 32)
    precondition(config.mouseScroll.horizontalScrollMode == .pixelSteps)
    precondition(config.mouseScroll.horizontalScrollLines == 3)
    precondition(config.mouseScroll.horizontalScrollPixels == 32)
}

func checkLegacyHorizontalActionPixelsMigratesToHorizontalPixels() throws {
    let data = Data("""
    {
      "mouseScroll": {
        "verticalScrollMode": "lineSteps",
        "verticalScrollLines": 6,
        "horizontalActionPixels": 64
      }
    }
    """.utf8)

    let config = try JSONDecoder().decode(AppConfig.self, from: data)
    precondition(config.mouseScroll.verticalScrollMode == .lineSteps)
    precondition(config.mouseScroll.verticalScrollLines == 6)
    precondition(config.mouseScroll.horizontalScrollMode == .pixelSteps)
    precondition(config.mouseScroll.horizontalScrollPixels == 64)
}

func checkSecondaryCatalogHidesPrimaryButton() {
    let inputs = SecondaryInputCatalog.allInputs(excluding: .button3)

    precondition(!inputs.contains(.button(.button3)))
    precondition(inputs.contains(.button(.button4)))
    precondition(inputs.contains(.scroll(.up)))
    precondition(inputs.contains(.scroll(.down)))
}

func checkMappingLookupFindsButtonAndScrollMappings() {
    var settings = HoldComboSettings.default
    let close = KeyboardShortcut(modifiers: [.command], keyCode: 13, keyLabel: "W")
    let nextTab = KeyboardShortcut(modifiers: [.control], keyCode: 48, keyLabel: "Tab")

    settings.upsertMapping(primaryButton: .button3, secondary: .button(.button4), enabled: true, shortcut: close)
    settings.upsertMapping(primaryButton: .button3, secondary: .scroll(.up), enabled: true, shortcut: nextTab)

    precondition(settings.mapping(primaryButton: .button3, secondary: .button(.button4))?.effectiveAction == .customShortcut(close))
    precondition(settings.mapping(primaryButton: .button3, secondary: .scroll(.up))?.effectiveAction == .customShortcut(nextTab))
}

func checkDisabledPrimaryPassesThrough() {
    var settings = HoldComboSettings.default
    settings.setLayerEnabled(false, for: .button3)

    let engine = MappingEngine()
    let decision = engine.handle(.buttonDown(.button3), settings: settings)

    precondition(decision == .passThrough)
    precondition(engine.activePrimaryButton == nil)
}

func checkDisabledSecondaryMappingPassesThrough() {
    var settings = HoldComboSettings.default
    let shortcut = KeyboardShortcut(modifiers: [.command], keyCode: 13, keyLabel: "W")
    settings.upsertMapping(primaryButton: .button3, secondary: .button(.button4), enabled: false, shortcut: shortcut)

    let engine = MappingEngine()
    precondition(engine.handle(.buttonDown(.button3), settings: settings) == .passThrough)
    precondition(engine.handle(.buttonDown(.button4), settings: settings) == .passThrough)
    precondition(engine.executedActions.isEmpty)
}

func checkActiveComboExecutesShortcutAndBlocksOriginalInput() {
    var settings = HoldComboSettings.default
    let shortcut = KeyboardShortcut(modifiers: [.command], keyCode: 13, keyLabel: "W")
    settings.upsertMapping(primaryButton: .button3, secondary: .button(.button4), enabled: true, shortcut: shortcut)

    let engine = MappingEngine()
    precondition(engine.handle(.buttonDown(.button3), settings: settings) == .passThrough)

    let decision = engine.handle(.buttonDown(.button4), settings: settings)

    precondition(decision == .executeAction(.customShortcut(shortcut), blockOriginalInput: true))
    precondition(decision.shouldBlockOriginalInput == true)
    precondition(engine.executedActions == [.customShortcut(shortcut)])
}

func checkComboCanRepeatWhilePrimaryIsHeld() {
    var settings = HoldComboSettings.default
    let shortcut = KeyboardShortcut(modifiers: [.command], keyCode: 13, keyLabel: "W")
    settings.upsertMapping(primaryButton: .button3, secondary: .button(.button4), enabled: true, shortcut: shortcut)

    let engine = MappingEngine()
    precondition(engine.handle(.buttonDown(.button3), settings: settings) == .passThrough)

    precondition(engine.handle(.buttonDown(.button4), settings: settings) == .executeAction(.customShortcut(shortcut), blockOriginalInput: true))
    precondition(engine.handle(.buttonUp(.button4), settings: settings) == .consumeButtonAction(blockOriginalInput: true))
    precondition(engine.handle(.buttonDown(.button4), settings: settings) == .executeAction(.customShortcut(shortcut), blockOriginalInput: true))
    precondition(engine.executedActions == [.customShortcut(shortcut), .customShortcut(shortcut)])
    precondition(engine.activePrimaryButton == .button3)
}

func checkSecondaryComboDoesNotEndHeldComboLayer() {
    var settings = HoldComboSettings.default
    let shortcut = KeyboardShortcut(modifiers: [.command], keyCode: 13, keyLabel: "W")
    let spotlight = KeyboardShortcut(modifiers: [.command], keyCode: 49, keyLabel: "Space")
    settings.upsertMapping(primaryButton: .button3, secondary: .button(.button4), enabled: true, shortcut: shortcut)
    settings.upsertMapping(primaryButton: .button3, secondary: .button(.middle), enabled: true, shortcut: spotlight)

    let engine = MappingEngine()
    precondition(engine.handle(.buttonDown(.button3), settings: settings) == .passThrough)
    precondition(engine.handle(.buttonDown(.middle), settings: settings) == .executeAction(.customShortcut(spotlight), blockOriginalInput: true))
    precondition(engine.handle(.buttonUp(.middle), settings: settings) == .consumeButtonAction(blockOriginalInput: true))
    precondition(engine.activePrimaryButton == .button3)
    precondition(engine.handle(.buttonDown(.button4), settings: settings) == .executeAction(.customShortcut(shortcut), blockOriginalInput: true))
    precondition(engine.executedActions == [.customShortcut(spotlight), .customShortcut(shortcut)])
}

func checkUnmappedSecondaryKeepsHeldComboLayerActive() {
    var settings = HoldComboSettings.default
    let shortcut = KeyboardShortcut(modifiers: [.command], keyCode: 13, keyLabel: "W")
    settings.upsertMapping(primaryButton: .button3, secondary: .button(.button4), enabled: true, shortcut: shortcut)

    let engine = MappingEngine()
    precondition(engine.handle(.buttonDown(.button3), settings: settings) == .passThrough)
    precondition(engine.handle(.buttonDown(.middle), settings: settings) == .passThrough)
    precondition(engine.activePrimaryButton == .button3)
    precondition(engine.handle(.buttonDown(.button4), settings: settings) == .executeAction(.customShortcut(shortcut), blockOriginalInput: true))
    precondition(engine.executedActions == [.customShortcut(shortcut)])
}

func checkBlockOriginalCanBeDisabled() {
    var settings = HoldComboSettings.default
    settings.blockOriginalSecondaryInput = false
    let shortcut = KeyboardShortcut(modifiers: [.control], keyCode: 48, keyLabel: "Tab")
    settings.upsertMapping(primaryButton: .button3, secondary: .scroll(.up), enabled: true, shortcut: shortcut)

    let engine = MappingEngine()
    _ = engine.handle(.buttonDown(.button3), settings: settings)

    let decision = engine.handle(.scroll(.up), settings: settings)

    precondition(decision == .executeAction(.customShortcut(shortcut), blockOriginalInput: false))
    precondition(decision.shouldBlockOriginalInput == false)
}

func checkUnblockedButtonComboStillConsumesButtonAction() {
    var settings = HoldComboSettings.default
    settings.blockOriginalSecondaryInput = false
    let shortcut = KeyboardShortcut(modifiers: [.command], keyCode: 13, keyLabel: "W")
    settings.upsertMapping(primaryButton: .button3, secondary: .button(.button4), enabled: true, shortcut: shortcut)

    let engine = MappingEngine()
    precondition(engine.handle(.buttonDown(.button3), settings: settings) == .passThrough)
    let decision = engine.handle(.buttonDown(.button4), settings: settings)

    precondition(decision == .executeAction(.customShortcut(shortcut), blockOriginalInput: false))
    precondition(engine.handle(.buttonUp(.button4), settings: settings) == .consumeButtonAction(blockOriginalInput: false))
}

func checkCatalogActionCanDriveCombo() {
    var settings = HoldComboSettings.default
    settings.upsertMapping(
        primaryButton: .button3,
        secondary: .scroll(.down),
        enabled: true,
        action: .catalogAction(actionId: "previous_tab")
    )

    let engine = MappingEngine()
    _ = engine.handle(.buttonDown(.button3), settings: settings)
    let decision = engine.handle(.scroll(.down), settings: settings)

    precondition(decision == .executeAction(.catalogAction(actionId: "previous_tab"), blockOriginalInput: true))
    precondition(ActionLibrary.definition(id: "previous_tab")?.defaultShortcut?.displayString == "Ctrl + Shift + Tab")
}

func checkHorizontalScrollActionsAreAvailable() {
    let scrollLeft = ActionLibrary.definition(id: "scroll_left")
    let scrollRight = ActionLibrary.definition(id: "scroll_right")

    precondition(scrollLeft?.name == "Scroll Left")
    precondition(scrollRight?.name == "Scroll Right")
    precondition(scrollLeft?.category == .navigation)
    precondition(scrollRight?.category == .navigation)
    precondition(scrollLeft?.kind == .systemControl)
    precondition(scrollRight?.kind == .systemControl)
    precondition(UserAction.catalogAction(actionId: "scroll_left").isExecutable == true)
    precondition(UserAction.catalogAction(actionId: "scroll_right").isExecutable == true)
}

func checkDefaultTrackpadGesturesExistWithMacOSPresets() {
    let settings = TrackpadSettings.default
    precondition(settings.captureMode == .privateRawTouch)
    precondition(settings.runtimeEnabled)
    precondition(settings.edgeWidthPercent == 25)
    precondition(TrackpadCaptureMode.allCases == [.privateRawTouch])

    for fingerCount in TrackpadFingerCount.allCases {
        let definitions = TrackpadGestureCatalog.definitions(for: fingerCount)
        precondition(!definitions.isEmpty)
        for definition in definitions {
            let mapping = settings.mapping(for: definition.gesture)
            precondition(mapping != nil)
            precondition(mapping?.enabled == false)
        }
    }

    precondition(settings.mapping(for: TrackpadGestureID(fingerCount: .three, kind: .swipeUp))?
        .effectiveAction == .catalogAction(actionId: "mission_control"))
    precondition(settings.mapping(for: TrackpadGestureID(fingerCount: .three, kind: .swipeLeft))?
        .effectiveAction == .catalogAction(actionId: "switch_space_left"))
    precondition(settings.mapping(for: TrackpadGestureID(fingerCount: .one, kind: .forceClick))?
        .effectiveAction == .catalogAction(actionId: "lookup"))
    precondition(TrackpadGestureID(fingerCount: .one, kind: .tap).nativeDefault?.displayName == "macOS Tap to Click")
    precondition(TrackpadGestureID(fingerCount: .two, kind: .tap).nativeDefault?.displayName == "macOS Secondary Click")
    precondition(TrackpadGestureID(fingerCount: .four, kind: .swipeUp).nativeDefault?.action == .catalogAction(actionId: "mission_control"))
    precondition(TrackpadGestureID(fingerCount: .three, kind: .tap).nativeDefault?.action == .catalogAction(actionId: "lookup"))
    precondition(TrackpadGestureID(fingerCount: .two, kind: .scrollDown).runtimeSupport(captureMode: .publicListener) == .planned)
    precondition(TrackpadGestureID(fingerCount: .two, kind: .scrollDown).runtimeSupport(captureMode: .privateRawTouch) == .planned)
    precondition(TrackpadGestureID(fingerCount: .two, kind: .swipeLeft).runtimeSupport(captureMode: .publicListener) == .planned)
    precondition(TrackpadGestureID(fingerCount: .two, kind: .swipeLeft).runtimeSupport(captureMode: .privateRawTouch) == .planned)
    precondition(TrackpadGestureID(fingerCount: .one, kind: .longPress).runtimeSupport(captureMode: .privateRawTouch) == .planned)
    precondition(TrackpadGestureID(fingerCount: .two, kind: .tap).runtimeSupport(captureMode: .privateRawTouch) == .privateRawTouch)
    precondition(TrackpadGestureID(fingerCount: .two, kind: .doubleTap).runtimeSupport(captureMode: .privateRawTouch) == .privateRawTouch)
    precondition(TrackpadGestureID(fingerCount: .two, kind: .longPress).runtimeSupport(captureMode: .privateRawTouch) == .privateRawTouch)
    precondition(TrackpadGestureID(fingerCount: .three, kind: .swipeLeft).runtimeSupport(captureMode: .publicListener) == .systemOwned)
    precondition(TrackpadGestureID(fingerCount: .three, kind: .swipeLeft).runtimeSupport(captureMode: .privateRawTouch) == .privateRawTouch)
    precondition(TrackpadGestureID(fingerCount: .four, kind: .swipeRight).runtimeSupport(captureMode: .publicListener) == .systemOwned)
    precondition(TrackpadGestureID(fingerCount: .four, kind: .swipeRight).runtimeSupport(captureMode: .privateRawTouch) == .privateRawTouch)
    precondition(TrackpadGestureID(fingerCount: .three, kind: .tap).runtimeSupport(captureMode: .privateRawTouch) == .privateRawTouch)
    precondition(TrackpadGestureID(fingerCount: .three, kind: .longPress).runtimeSupport(captureMode: .privateRawTouch) == .privateRawTouch)
    precondition(TrackpadGestureID(fingerCount: .three, kind: .doubleTap).runtimeSupport(captureMode: .privateRawTouch) == .planned)
    precondition(TrackpadGestureID(fingerCount: .four, kind: .tap).runtimeSupport(captureMode: .privateRawTouch) == .privateRawTouch)
    precondition(TrackpadGestureID(fingerCount: .four, kind: .longPress).runtimeSupport(captureMode: .privateRawTouch) == .privateRawTouch)
    precondition(TrackpadGestureID(fingerCount: .four, kind: .doubleTap).runtimeSupport(captureMode: .privateRawTouch) == .planned)
    precondition(settings.activeCount(for: .three) == 0)
    precondition(settings.activeCount(for: .three, captureMode: .privateRawTouch) == 0)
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
        precondition(settings.mapping(for: gesture) == nil)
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
    precondition(settings.captureMode == .privateRawTouch)
    precondition(settings.edgeWidthPercent == 25)

    var mutable = TrackpadSettings(captureMode: .publicListener)
    precondition(mutable.captureMode == .privateRawTouch)
    mutable.setCaptureMode(.publicListener)
    precondition(mutable.captureMode == .privateRawTouch)
}

func checkNativeTrackpadGestureResetSemantics() {
    let gesture = TrackpadGestureID(fingerCount: .four, kind: .swipeUp)
    var settings = TrackpadSettings.default
    settings.upsertMapping(gesture: gesture, enabled: true, action: .catalogAction(actionId: "new_tab"))

    let customMapping = settings.mapping(for: gesture)
    precondition(customMapping?.suppressesNativeDefault == true)
    precondition(customMapping?.usesSystemDefault == false)

    settings.resetToSystemDefault(for: gesture)
    let resetMapping = settings.mapping(for: gesture)
    precondition(resetMapping?.enabled == false)
    precondition(resetMapping?.effectiveAction == .noAction)
    precondition(resetMapping?.usesSystemDefault == true)
    precondition(resetMapping?.suppressesNativeDefault == false)
}

func checkLegacyScrollWheelSettingsAreIgnored() throws {
    let data = Data("""
    {
      "holdCombo": {
        "layers": [],
        "blockOriginalSecondaryInput": true,
        "scrollWheel": { "invertDirection": true }
      },
      "buttonActions": { "profiles": [] },
      "trackpad": { "mappings": [] }
    }
    """.utf8)

    let config = try JSONDecoder().decode(AppConfig.self, from: data)
    precondition(config.holdCombo.blockOriginalSecondaryInput == true)
    precondition(config.holdCombo.layers.count == MouseButton.allCases.count)
}

func checkLossyConfigDecodeKeepsValidMappings() throws {
    let data = Data("""
    {
      "buttonActions": {
        "profiles": [
          {
            "button": 3,
            "mappings": [
              {
                "trigger": "singleClick",
                "enabled": true,
                "action": { "kind": "catalogAction", "actionId": "back" }
              },
              {
                "trigger": "removedTrigger",
                "enabled": true,
                "action": { "kind": "catalogAction", "actionId": "forward" }
              }
            ]
          }
        ]
      },
      "trackpad": {
        "mappings": [
          {
            "gesture": { "fingerCount": 3, "kind": "tap" },
            "enabled": true,
            "action": { "kind": "catalogAction", "actionId": "new_tab" }
          },
          {
            "gesture": { "fingerCount": 3, "kind": "removedGesture" },
            "enabled": true,
            "action": { "kind": "catalogAction", "actionId": "close_tab" }
          },
          {
            "gesture": { "fingerCount": 4, "kind": "swipeUp" },
            "enabled": true,
            "action": { "kind": "catalogAction", "actionId": "mission_control" }
          }
        ]
      }
    }
    """.utf8)

    let config = try JSONDecoder().decode(AppConfig.self, from: data)
    precondition(config.buttonActions.mapping(button: .button3, trigger: .singleClick)?.isActive == true)
    precondition(config.buttonActions.mapping(button: .button3, trigger: .doubleClick)?.isActive == false)
    precondition(config.trackpad.mapping(for: TrackpadGestureID(fingerCount: .three, kind: .tap))?.isActive == true)
    precondition(config.trackpad.mapping(for: TrackpadGestureID(fingerCount: .four, kind: .swipeUp))?.isActive == true)
}

func checkTrackpadGestureCanStoreCatalogAction() {
    var settings = TrackpadSettings.default
    let gesture = TrackpadGestureID(fingerCount: .three, kind: .swipeLeft)
    settings.upsertMapping(gesture: gesture, enabled: true, action: .catalogAction(actionId: "switch_space_left"))

    let mapping = settings.mapping(for: gesture)
    precondition(mapping?.enabled == true)
    precondition(mapping?.effectiveAction == .catalogAction(actionId: "switch_space_left"))
    precondition(settings.activeCount(for: .three) == 1)
    precondition(settings.activeCount(for: .three, captureMode: .publicListener) == 0)
    precondition(settings.activeCount(for: .three, captureMode: .privateRawTouch) == 1)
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

    precondition(settings.activeCount(for: .two, captureMode: .publicListener) == 0)
    precondition(settings.activeCount(for: .two, captureMode: .privateRawTouch) == 1)
    precondition(settings.activeCount(for: .three, captureMode: .publicListener) == 0)
    precondition(settings.activeCount(for: .three, captureMode: .privateRawTouch) == 1)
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
    precondition(rightOneFingerTop.canRun(captureMode: .privateRawTouch))
    precondition(!rightOneFingerTop.canRun(captureMode: .publicListener))
    precondition(!rightTwoFingerTop.canRun(captureMode: .privateRawTouch))
    precondition(!holdOneFingerTop.canRun(captureMode: .privateRawTouch))
    precondition(holdTwoFingerTop.canRun(captureMode: .privateRawTouch))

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

    precondition(settings.mapping(for: rightOneFingerTop)?.effectiveAction == .catalogAction(actionId: "mission_control"))
    precondition(settings.mapping(for: downOneFingerTop)?.effectiveAction == .catalogAction(actionId: "show_desktop"))
    precondition(settings.mapping(for: holdTwoFingerTop)?.effectiveAction == .catalogAction(actionId: "smart_zoom"))
    precondition(settings.mapping(for: rightTwoFingerTop) == nil)
    precondition(settings.mapping(for: holdOneFingerTop) == nil)
}

/// I12: DOWN tới app thì dragged/UP phải tới (không dính chuột); DOWN bị nuốt thì dragged/UP phải nuốt.
func checkPressLedgerNeverLeavesHalfAPress() {
    var ledger = PressLedger()
    _ = ledger.resolve(.down, button: .button3, fsmPasses: true)
    precondition(ledger.resolve(.dragged, button: .button3, fsmPasses: false) == .forcePass)
    precondition(ledger.resolve(.up, button: .button3, fsmPasses: false) == .forcePass)

    _ = ledger.resolve(.down, button: .left, fsmPasses: false)
    precondition(ledger.resolve(.dragged, button: .left, fsmPasses: true) == .forceSwallow)
    precondition(ledger.resolve(.up, button: .left, fsmPasses: true) == .forceSwallow)

    precondition(ledger.resolve(.up, button: .middle, fsmPasses: false) == .keep)
}

checkDefaultHoldComboSettingsAreSafe()
checkPressLedgerNeverLeavesHalfAPress()
try checkLeftButtonCannotBecomeComboPrimary()
checkDefaultButtonActionsAreAvailableButUnassigned()
checkDefaultMouseScrollDoesNotInvertWheel()
checkLookupCatalogActionIsExecutable()
checkSystemRescueShortcutsAreAvailable()
try checkArrowNavigationShortcutsIncludeFunction()
checkWindowArrangeAndResizeActionsAreAvailable()
try checkMouseScrollSettingRoundTrips()
try checkLegacyMouseScrollSettingsUseDefaults()
try checkLegacyHorizontalActionPixelsMigratesToHorizontalPixels()
try checkFeelTuningRoundTrips()
checkLeftEdgeForceGesturesArePrivateRawTouch()
checkSpecialPositionClassifierSplitsEdges()
checkSecondaryCatalogHidesPrimaryButton()
checkMappingLookupFindsButtonAndScrollMappings()
checkDisabledPrimaryPassesThrough()
checkDisabledSecondaryMappingPassesThrough()
checkActiveComboExecutesShortcutAndBlocksOriginalInput()
checkComboCanRepeatWhilePrimaryIsHeld()
checkSecondaryComboDoesNotEndHeldComboLayer()
checkUnmappedSecondaryKeepsHeldComboLayerActive()
checkBlockOriginalCanBeDisabled()
checkUnblockedButtonComboStillConsumesButtonAction()
checkCatalogActionCanDriveCombo()
checkHorizontalScrollActionsAreAvailable()
checkDefaultTrackpadGesturesExistWithMacOSPresets()
checkTrimmedTrackpadGesturesAreHidden()
try checkLegacyPublicTrackpadCaptureModeMigratesToPrivateRawTouch()
checkNativeTrackpadGestureResetSemantics()
try checkLegacyScrollWheelSettingsAreIgnored()
try checkLossyConfigDecodeKeepsValidMappings()
checkTrackpadGestureCanStoreCatalogAction()
checkTrackpadRunnableCountsIncludePublicEventsInPrivateMode()
checkScopedEdgeSpecialPositionsAreIndependent()

print("TapMouseCoreChecks passed")
