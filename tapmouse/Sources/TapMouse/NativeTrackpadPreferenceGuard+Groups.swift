import Foundation
import TapMouseCore

extension NativeTrackpadPreferenceGuard {
    // #41: static let (built once) instead of computed array per access.
    static let preferenceGroups: [PreferenceGroup] = [
        PreferenceGroup(
                name: "Tap to Click",
                gestures: [TrackpadGestureID(fingerCount: .one, kind: .tap)],
                writes: multitouchWrites(key: "Clicking", restoredFallbackValue: "1")
            ),
            PreferenceGroup(
                name: "One Finger Drag",
                gestures: [TrackpadGestureID(fingerCount: .one, kind: .drag)],
                writes: multitouchWrites(key: "Dragging", restoredFallbackValue: "0")
            ),
            PreferenceGroup(
                name: "Force Click",
                gestures: [TrackpadGestureID(fingerCount: .one, kind: .forceClick)],
                writes: [
                    PreferenceWrite(
                        domain: "NSGlobalDomain",
                        key: "com.apple.trackpad.forceClick",
                        valueType: .bool,
                        disabledValue: "false",
                        restoredFallbackValue: "true"
                    )
                ]
            ),
            PreferenceGroup(
                name: "Secondary Click",
                gestures: [
                    TrackpadGestureID(fingerCount: .one, kind: .cornerTap),
                    TrackpadGestureID(fingerCount: .two, kind: .tap)
                ],
                writes: multitouchWrites(key: "TrackpadRightClick", restoredFallbackValue: "1")
            ),
            PreferenceGroup(
                name: "Smart Zoom",
                gestures: [TrackpadGestureID(fingerCount: .two, kind: .doubleTap)],
                writes: multitouchWrites(key: "TrackpadTwoFingerDoubleTapGesture", restoredFallbackValue: "1")
            ),
            PreferenceGroup(
                name: "Look Up",
                gestures: [TrackpadGestureID(fingerCount: .three, kind: .tap)],
                writes: multitouchWrites(key: "TrackpadThreeFingerTapGesture", restoredFallbackValue: "2")
                    + [
                        PreferenceWrite(
                            domain: "NSGlobalDomain",
                            key: "com.apple.trackpad.threeFingerTapGesture",
                            valueType: .int,
                            disabledValue: "0",
                            restoredFallbackValue: "2"
                        ),
                        PreferenceWrite(
                            domain: "NSGlobalDomain",
                            key: "com.apple.trackpad.threeFingerTapGesture",
                            valueType: .int,
                            disabledValue: "0",
                            restoredFallbackValue: "2",
                            currentHost: true
                        )
                    ]
            ),
            PreferenceGroup(
                name: "Three/Four Finger Tap",
                gestures: [
                    TrackpadGestureID(fingerCount: .three, kind: .tap),
                    TrackpadGestureID(fingerCount: .four, kind: .tap)
                ],
                writes: forceClickSuppressionWrites()
            ),
            PreferenceGroup(
                name: "Vertical Swipe",
                gestures: [
                    TrackpadGestureID(fingerCount: .three, kind: .swipeUp),
                    TrackpadGestureID(fingerCount: .three, kind: .swipeDown),
                    TrackpadGestureID(fingerCount: .four, kind: .swipeUp),
                    TrackpadGestureID(fingerCount: .four, kind: .swipeDown)
                ],
                writes: multitouchWrites(key: "TrackpadThreeFingerVertSwipeGesture", restoredFallbackValue: "2")
                    + multitouchWrites(key: "TrackpadFourFingerVertSwipeGesture", restoredFallbackValue: "2")
            ),
            PreferenceGroup(
                name: "Horizontal Swipe",
                gestures: [
                    TrackpadGestureID(fingerCount: .three, kind: .swipeLeft),
                    TrackpadGestureID(fingerCount: .three, kind: .swipeRight),
                    TrackpadGestureID(fingerCount: .four, kind: .swipeLeft),
                    TrackpadGestureID(fingerCount: .four, kind: .swipeRight)
                ],
                writes: multitouchWrites(key: "TrackpadThreeFingerHorizSwipeGesture", restoredFallbackValue: "1")
                    + multitouchWrites(key: "TrackpadFourFingerHorizSwipeGesture", restoredFallbackValue: "2")
            )
    ]

    static func multitouchWrites(key: String, restoredFallbackValue: String) -> [PreferenceWrite] {
        let domains = [
            "com.apple.AppleMultitouchTrackpad",
            "com.apple.driver.AppleBluetoothMultitouch.trackpad"
        ]

        return domains.flatMap { domain in
            [
                PreferenceWrite(
                    domain: domain,
                    key: key,
                    valueType: .int,
                    disabledValue: "0",
                    restoredFallbackValue: restoredFallbackValue
                ),
                PreferenceWrite(
                    domain: domain,
                    key: key,
                    valueType: .int,
                    disabledValue: "0",
                    restoredFallbackValue: restoredFallbackValue,
                    currentHost: true
                )
            ]
        }
    }

    static func forceClickSuppressionWrites() -> [PreferenceWrite] {
        let domains = [
            "com.apple.AppleMultitouchTrackpad",
            "com.apple.driver.AppleBluetoothMultitouch.trackpad"
        ]

        return domains.flatMap { domain in
            [
                PreferenceWrite(
                    domain: domain,
                    key: "ForceSuppressed",
                    valueType: .bool,
                    disabledValue: "true",
                    restoredFallbackValue: "false"
                ),
                PreferenceWrite(
                    domain: domain,
                    key: "ForceSuppressed",
                    valueType: .bool,
                    disabledValue: "true",
                    restoredFallbackValue: "false",
                    currentHost: true
                ),
                PreferenceWrite(
                    domain: domain,
                    key: "ActuateDetents",
                    valueType: .bool,
                    disabledValue: "false",
                    restoredFallbackValue: "true"
                ),
                PreferenceWrite(
                    domain: domain,
                    key: "ActuateDetents",
                    valueType: .bool,
                    disabledValue: "false",
                    restoredFallbackValue: "true",
                    currentHost: true
                )
            ]
        }
    }
}
