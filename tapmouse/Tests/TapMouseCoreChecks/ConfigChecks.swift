import Foundation
import TapMouseCore

func checkDefaultMouseScrollDoesNotInvertWheel() {
    let config = AppConfig.default
    expectEqual(config.mouseScroll.invertWheelDirection, false)
    expectEqual(config.mouseScroll.verticalScrollMode, .macOSAccelerated)
    expectEqual(config.mouseScroll.verticalScrollLines, 3)
    expectEqual(config.mouseScroll.verticalScrollPixels, 48)
    expectEqual(config.mouseScroll.horizontalActionPixels, 32)
    expectEqual(config.mouseScroll.horizontalScrollMode, .pixelSteps)
    expectEqual(config.mouseScroll.horizontalScrollLines, 3)
    expectEqual(config.mouseScroll.horizontalScrollPixels, 32)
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

    expectEqual(decoded.buttonActions.timing.doubleClickWindowMS, 280)
    expectEqual(decoded.buttonActions.timing.minimumDoubleClickIntervalMS, 90)
    expectEqual(decoded.buttonActions.timing.longHoldDelayMS, 650)
    expectEqual(decoded.trackpad.tuning.tapTimeoutMS, 450)
    expectEqual(decoded.trackpad.tuning.holdDurationMS, 620)
    expectEqual(decoded.trackpad.tuning.holdDuration, 0.62)
    expectEqual(decoded.trackpad.tuning.touchEndDebounceMS, 95)
    expectEqual(decoded.trackpad.tuning.tapMovementThresholdPermille, 82)
    expectEqual(decoded.trackpad.tuning.rawSwipeDistancePermille, 48)
    expectEqual(decoded.trackpad.tuning.perFingerSwipeDistancePermille, 24)
    expectEqual(decoded.trackpad.tuning.rawSwipeAxisDominancePercent, 115)
    expectEqual(decoded.trackpad.tuning.rawSwipeOneShotWindowMS, 220)
    expectEqual(decoded.trackpad.tuning.doubleTapWindowMS, 300)
    expectEqual(decoded.trackpad.tuning.leftForceEdgeWidthPercent, 12)
    expectEqual(decoded.trackpad.tuning.rightEdgeWidthPercent, 13)
    expectEqual(decoded.trackpad.tuning.topEdgeHeightPercent, 14)
    expectEqual(decoded.trackpad.tuning.bottomEdgeHeightPercent, 15)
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

    expectEqual(decoded.mouseScroll.invertWheelDirection, true)
    expectEqual(decoded.mouseScroll.verticalScrollMode, .pixelSteps)
    expectEqual(decoded.mouseScroll.verticalScrollLines, 5)
    expectEqual(decoded.mouseScroll.verticalScrollPixels, 72)
    expectEqual(decoded.mouseScroll.horizontalActionPixels, 24)
    expectEqual(decoded.mouseScroll.horizontalScrollMode, .lineSteps)
    expectEqual(decoded.mouseScroll.horizontalScrollLines, 7)
    expectEqual(decoded.mouseScroll.horizontalScrollPixels, 24)
}

func checkLegacyMouseScrollSettingsUseDefaults() throws {
    let data = Data("""
    {
      "mouseScroll": { "invertWheelDirection": true }
    }
    """.utf8)

    let config = try JSONDecoder().decode(AppConfig.self, from: data)
    expectEqual(config.mouseScroll.invertWheelDirection, true)
    expectEqual(config.mouseScroll.verticalScrollMode, .macOSAccelerated)
    expectEqual(config.mouseScroll.verticalScrollLines, 3)
    expectEqual(config.mouseScroll.verticalScrollPixels, 48)
    expectEqual(config.mouseScroll.horizontalActionPixels, 32)
    expectEqual(config.mouseScroll.horizontalScrollMode, .pixelSteps)
    expectEqual(config.mouseScroll.horizontalScrollLines, 3)
    expectEqual(config.mouseScroll.horizontalScrollPixels, 32)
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
    expectEqual(config.mouseScroll.verticalScrollMode, .lineSteps)
    expectEqual(config.mouseScroll.verticalScrollLines, 6)
    expectEqual(config.mouseScroll.horizontalScrollMode, .pixelSteps)
    expectEqual(config.mouseScroll.horizontalScrollPixels, 64)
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
    expectEqual(config.holdCombo.blockOriginalSecondaryInput, true)
    expectEqual(config.holdCombo.layers.count, MouseButton.allCases.count)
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
    expectEqual(config.buttonActions.mapping(button: .button3, trigger: .singleClick)?.isActive, true)
    expectEqual(config.buttonActions.mapping(button: .button3, trigger: .doubleClick)?.isActive, false)
    expectEqual(config.trackpad.mapping(for: TrackpadGestureID(fingerCount: .three, kind: .tap))?.isActive, true)
    expectEqual(config.trackpad.mapping(for: TrackpadGestureID(fingerCount: .four, kind: .swipeUp))?.isActive, true)
}

func runConfigChecks() throws {
    checkDefaultMouseScrollDoesNotInvertWheel()
    try checkFeelTuningRoundTrips()
    try checkMouseScrollSettingRoundTrips()
    try checkLegacyMouseScrollSettingsUseDefaults()
    try checkLegacyHorizontalActionPixelsMigratesToHorizontalPixels()
    try checkLegacyScrollWheelSettingsAreIgnored()
    try checkLossyConfigDecodeKeepsValidMappings()
}
