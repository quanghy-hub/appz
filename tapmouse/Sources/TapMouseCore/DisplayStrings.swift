import AppzHotKey
import Foundation

public enum TapMouseStrings {
    public enum MouseButtons {
        public static func displayName(_ button: MouseButton) -> String {
            switch button {
            case .left: "Left Click"
            case .right: "Right Click"
            case .middle: "Middle Button"
            case .button3: "Button 3"
            case .button4: "Button 4"
            }
        }

        public static func shortName(_ button: MouseButton) -> String {
            switch button {
            case .left: "Left"
            case .right: "Right"
            case .middle: "Middle"
            case .button3: "Button 3"
            case .button4: "Button 4"
            }
        }
    }

    public enum ScrollDirections {
        public static func displayName(_ direction: ScrollDirection) -> String {
            switch direction {
            case .up: "Scroll Up"
            case .down: "Scroll Down"
            }
        }
    }

    public enum KeyModifiers {
        public static func displayName(_ modifier: AppzKeyModifier) -> String {
            switch modifier {
            case .command: "Cmd"
            case .control: "Ctrl"
            case .option: "Option"
            case .shift: "Shift"
            case .function: "Fn"
            }
        }
    }

    public enum ButtonTriggers {
        public static func displayName(_ trigger: ButtonTrigger) -> String {
            switch trigger {
            case .singleClick: "Single Click"
            case .doubleClick: "Double Click"
            case .longHold: "Long Hold"
            }
        }
    }

    public enum TrackpadFingerCounts {
        public static func displayName(_ fingerCount: TrackpadFingerCount) -> String {
            "\(fingerCount.rawValue) Finger\(fingerCount.rawValue == 1 ? "" : "s")"
        }
    }

    public enum TrackpadGestureCategories {
        public static func displayName(_ category: TrackpadGestureCategory) -> String {
            switch category {
            case .tap: "Tap"
            case .swipe: "Swipe"
            case .scroll: "Scroll"
            case .drag: "Drag"
            case .edge: "Edge"
            }
        }
    }

    public enum TrackpadGestureKinds {
        public static func displayName(_ kind: TrackpadGestureKind) -> String {
            switch kind {
            case .tap: "Tap"
            case .doubleTap: "Double Tap"
            case .longPress: "Long Press"
            case .forceClick: "Force Click"
            case .drag: "Drag"
            case .scrollUp: "Scroll Up"
            case .scrollDown: "Scroll Down"
            case .scrollLeft: "Scroll Left"
            case .scrollRight: "Scroll Right"
            case .swipeUp: "Swipe Up"
            case .swipeDown: "Swipe Down"
            case .swipeLeft: "Swipe Left"
            case .swipeRight: "Swipe Right"
            case .edgeSwipeLeft: "Right Edge Swipe Left"
            case .edgeSwipeRight: "Left Edge Swipe Right"
            case .edgeSwipeUp: "Edge Swipe Up"
            case .edgeSwipeDown: "Edge Swipe Down"
            case .cornerTap: "Corner Tap"
            case .leftEdgeForceTop, .leftEdgeForceMiddle, .leftEdgeForceBottom,
                 .rightEdgeForceTop, .rightEdgeForceMiddle, .rightEdgeForceBottom,
                 .topEdgeForceLeft, .topEdgeForceCenterLeft, .topEdgeForceCenterRight, .topEdgeForceRight,
                 .bottomEdgeForceLeft, .bottomEdgeForceCenterLeft, .bottomEdgeForceCenterRight,
                 .bottomEdgeForceRight:
                edgeForceDisplayName(kind)
            }
        }

        /// 14 vị trí edge-force tách riêng để complexity ≤ 20 (SwiftLint).
        private static func edgeForceDisplayName(_ kind: TrackpadGestureKind) -> String {
            switch kind {
            case .leftEdgeForceTop: "Left Edge Swipe Right Top"
            case .leftEdgeForceMiddle: "Left Edge Swipe Right Middle"
            case .leftEdgeForceBottom: "Left Edge Swipe Right Bottom"
            case .rightEdgeForceTop: "Right Edge Swipe Left Top"
            case .rightEdgeForceMiddle: "Right Edge Swipe Left Middle"
            case .rightEdgeForceBottom: "Right Edge Swipe Left Bottom"
            case .topEdgeForceLeft: "Top Edge Swipe Down Left"
            case .topEdgeForceCenterLeft: "Top Edge Swipe Down Center Left"
            case .topEdgeForceCenterRight: "Top Edge Swipe Down Center Right"
            case .topEdgeForceRight: "Top Edge Swipe Down Right"
            case .bottomEdgeForceLeft: "Bottom Edge Swipe Up Left"
            case .bottomEdgeForceCenterLeft: "Bottom Edge Swipe Up Center Left"
            case .bottomEdgeForceCenterRight: "Bottom Edge Swipe Up Center Right"
            case .bottomEdgeForceRight: "Bottom Edge Swipe Up Right"
            default: "" // Không reachable với enum hiện tại — defensive
            }
        }

        /// Tên vị trí ngắn gọn (không có hướng swipe) cho các kind edge-force,
        /// dùng để ghép với edgeScope direction trong TrackpadGestureID.displayName.
        /// Ví dụ: .leftEdgeForceTop → "Left Edge Top".
        static func edgeForcePositionName(_ kind: TrackpadGestureKind) -> String {
            switch kind {
            case .leftEdgeForceTop: "Left Edge Top"
            case .leftEdgeForceMiddle: "Left Edge Middle"
            case .leftEdgeForceBottom: "Left Edge Bottom"
            case .rightEdgeForceTop: "Right Edge Top"
            case .rightEdgeForceMiddle: "Right Edge Middle"
            case .rightEdgeForceBottom: "Right Edge Bottom"
            case .topEdgeForceLeft: "Top Edge Left"
            case .topEdgeForceCenterLeft: "Top Edge Center Left"
            case .topEdgeForceCenterRight: "Top Edge Center Right"
            case .topEdgeForceRight: "Top Edge Right"
            case .bottomEdgeForceLeft: "Bottom Edge Left"
            case .bottomEdgeForceCenterLeft: "Bottom Edge Center Left"
            case .bottomEdgeForceCenterRight: "Bottom Edge Center Right"
            case .bottomEdgeForceRight: "Bottom Edge Right"
            default: "" // Không reachable với enum hiện tại — defensive
            }
        }
    }

    public enum TrackpadRuntimeSupports {
        public static func displayName(_ support: TrackpadRuntimeSupport) -> String {
            switch support {
            case .supported: "Runtime supported"
            case .privateRawTouch: "Private raw touch"
            case .systemOwned: "macOS gesture"
            case .planned: "Needs recognizer"
            }
        }

        public static func detail(_ support: TrackpadRuntimeSupport) -> String {
            switch support {
            case .supported:
                "This gesture can be handled by the public event listener."
            case .privateRawTouch:
                "This gesture needs the private raw touch recognizer."
            case .systemOwned:
                "macOS usually consumes this gesture before apps can replace it."
            case .planned:
                "Configured for profile design; runtime needs a deeper recognizer."
            }
        }
    }

    public enum TrackpadCaptureModes {
        public static func displayName(_ mode: TrackpadCaptureMode) -> String {
            switch mode {
            case .publicListener: "Public listener"
            case .privateRawTouch: "Private raw touch"
            }
        }
    }

    public enum TrackpadConflictRules {
        public static func displayName(_ rule: TrackpadConflictRule) -> String {
            switch rule {
            case .allowBoth: "Allow both"
            case .preferCustom: "Prefer custom"
            case .requireModifier: "Require modifier"
            case .disabled: "Disable custom"
            }
        }
    }

    public enum TrackpadNativeDefaults {
        public static func displayName(for gesture: TrackpadGestureID) -> String? {
            switch (gesture.fingerCount, gesture.kind) {
            case (.one, .tap): "macOS Tap to Click"
            case (.one, .drag): "macOS Drag"
            case (.one, .forceClick): "macOS Force Click"
            case (.one, .cornerTap): "macOS Corner Click"
            case (.two, .tap): "macOS Secondary Click"
            case (.two, .doubleTap): "macOS Smart Zoom"
            case (.three, .tap): "macOS Look Up"
            case (.three, .swipeUp), (.four, .swipeUp): "macOS Mission Control"
            case (.three, .swipeDown), (.four, .swipeDown): "macOS App Expose"
            case (.three, .swipeLeft), (.four, .swipeLeft): "macOS Space Left"
            case (.three, .swipeRight), (.four, .swipeRight): "macOS Space Right"
            default: nil
            }
        }
    }
}
