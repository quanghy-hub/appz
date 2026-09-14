import Foundation

public struct TrackpadGestureDefinition: Codable, Hashable, Identifiable, Sendable {
    public var gesture: TrackpadGestureID
    public var detail: String

    public init(fingerCount: TrackpadFingerCount, kind: TrackpadGestureKind, detail: String) {
        gesture = TrackpadGestureID(fingerCount: fingerCount, kind: kind)
        self.detail = detail
    }

    public init(gesture: TrackpadGestureID, detail: String) {
        self.gesture = gesture
        self.detail = detail
    }

    public var id: String {
        gesture.id
    }
}

public struct TrackpadNativeDefault: Codable, Hashable, Sendable {
    public var action: UserAction
    public var displayName: String

    public init(action: UserAction, displayName: String) {
        self.action = action
        self.displayName = displayName
    }
}

public enum TrackpadGestureCatalog {
    public static let allDefinitions: [TrackpadGestureDefinition] =
        definitions(for: .one) + definitions(for: .two) + definitions(for: .three) + definitions(for: .four)

    public static func basicDefinitions(for fingerCount: TrackpadFingerCount) -> [TrackpadGestureDefinition] {
        definitions(for: fingerCount).filter { definition in
            definition.gesture.edgeScope == nil && definition.gesture.kind.category != .edge
        }
    }

    public static func definitions(for fingerCount: TrackpadFingerCount) -> [TrackpadGestureDefinition] {
        switch fingerCount {
        case .one:
            [
                def(.one, .tap, "macOS tap/click gesture."),
                def(.one, .doubleTap, "One-finger double tap."),
                def(.one, .forceClick, "macOS force click / pressure gesture."),
                def(.one, .edgeSwipeRight, "Start in the left edge and swipe right."),
                def(.one, .edgeSwipeLeft, "Start in the right edge and swipe left."),
                def(.one, .edgeSwipeDown, "Start in the top edge and swipe down."),
                def(.one, .edgeSwipeUp, "Start in the bottom edge and swipe up."),
                def(.one, .leftEdgeForceTop, "One-finger swipe right starting in the top half of the left trackpad edge zone."),
                def(.one, .leftEdgeForceBottom, "One-finger swipe right starting in the bottom half of the left trackpad edge zone."),
                def(.one, .topEdgeForceLeft, "One-finger swipe right starting in the left third of the top edge zone."),
                def(.one, .topEdgeForceCenterLeft, "One-finger swipe right starting in the middle third of the top edge zone."),
                def(.one, .topEdgeForceRight, "One-finger swipe right starting in the right third of the top edge zone."),
                def(.one, .bottomEdgeForceLeft, "One-finger swipe right starting in the left third of the bottom edge zone."),
                def(.one, .bottomEdgeForceCenterLeft, "One-finger swipe right starting in the middle third of the bottom edge zone."),
                def(.one, .bottomEdgeForceRight, "One-finger swipe right starting in the right third of the bottom edge zone."),
                def(.one, .cornerTap, "macOS corner secondary click zone.")
            ]
        case .two:
            [
                def(.two, .tap, "macOS secondary click / two-finger tap."),
                def(.two, .doubleTap, "Two-finger smart zoom style action."),
                def(.two, .longPress, "Two-finger hold.")
            ]
        case .three:
            [
                def(.three, .tap, "Three-finger tap."),
                def(.three, .longPress, "Three-finger hold."),
                def(.three, .swipeUp, "Mission Control style gesture; fingers move up."),
                def(.three, .swipeDown, "App Expose style gesture; fingers move down."),
                def(.three, .swipeLeft, "Switch space left; fingers move left."),
                def(.three, .swipeRight, "Switch space right; fingers move right.")
            ]
        case .four:
            [
                def(.four, .tap, "Four-finger tap."),
                def(.four, .longPress, "Four-finger hold."),
                def(.four, .swipeUp, "Mission Control style gesture; fingers move up."),
                def(.four, .swipeDown, "App Expose style gesture; fingers move down."),
                def(.four, .swipeLeft, "Switch space left; fingers move left."),
                def(.four, .swipeRight, "Switch space right; fingers move right.")
            ]
        }
    }

    private static func def(
        _ fingerCount: TrackpadFingerCount,
        _ kind: TrackpadGestureKind,
        _ detail: String
    ) -> TrackpadGestureDefinition {
        TrackpadGestureDefinition(fingerCount: fingerCount, kind: kind, detail: detail)
    }

    public static func defaultAction(for gesture: TrackpadGestureID) -> UserAction? {
        switch (gesture.fingerCount, gesture.kind) {
        case (.one, .forceClick), (.three, .tap):
            .catalogAction(actionId: "lookup")
        case (.two, .doubleTap):
            .catalogAction(actionId: "smart_zoom")
        case (.three, .swipeUp), (.four, .swipeUp):
            .catalogAction(actionId: "mission_control")
        case (.three, .swipeDown), (.four, .swipeDown):
            .catalogAction(actionId: "app_expose")
        case (.three, .swipeLeft), (.four, .swipeLeft):
            .catalogAction(actionId: "switch_space_left")
        case (.three, .swipeRight), (.four, .swipeRight):
            .catalogAction(actionId: "switch_space_right")
        default:
            nil
        }
    }

    public static func nativeDefault(for gesture: TrackpadGestureID) -> TrackpadNativeDefault? {
        let action = defaultAction(for: gesture) ?? .noAction
        guard let displayName = TapMouseStrings.TrackpadNativeDefaults.displayName(for: gesture) else {
            return nil
        }
        return TrackpadNativeDefault(action: action, displayName: displayName)
    }
}
