import Foundation

public enum TrackpadFingerCount: Int, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case one = 1
    case two = 2
    case three = 3
    case four = 4

    public var id: Int {
        rawValue
    }

    public var displayName: String {
        TapMouseStrings.TrackpadFingerCounts.displayName(self)
    }
}

public enum TrackpadGestureCategory: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case tap = "Tap"
    case swipe = "Swipe"
    case scroll = "Scroll"
    case drag = "Drag"
    case edge = "Edge"

    public var id: String {
        rawValue
    }

    public var displayName: String {
        TapMouseStrings.TrackpadGestureCategories.displayName(self)
    }
}

public enum TrackpadGestureKind: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case tap
    case doubleTap
    case longPress
    case forceClick
    case drag
    case scrollUp
    case scrollDown
    case scrollLeft
    case scrollRight
    case swipeUp
    case swipeDown
    case swipeLeft
    case swipeRight
    case edgeSwipeLeft
    case edgeSwipeRight
    case edgeSwipeUp
    case edgeSwipeDown
    case leftEdgeForceTop
    case leftEdgeForceMiddle
    case leftEdgeForceBottom
    case rightEdgeForceTop
    case rightEdgeForceMiddle
    case rightEdgeForceBottom
    case topEdgeForceLeft
    case topEdgeForceCenterLeft
    case topEdgeForceCenterRight
    case topEdgeForceRight
    case bottomEdgeForceLeft
    case bottomEdgeForceCenterLeft
    case bottomEdgeForceCenterRight
    case bottomEdgeForceRight
    case cornerTap

    public var id: String {
        rawValue
    }

    public var displayName: String {
        TapMouseStrings.TrackpadGestureKinds.displayName(self)
    }

    public var category: TrackpadGestureCategory {
        switch self {
        case .tap, .doubleTap, .longPress, .forceClick, .cornerTap:
            .tap
        case .swipeUp, .swipeDown, .swipeLeft, .swipeRight:
            .swipe
        case .scrollUp, .scrollDown, .scrollLeft, .scrollRight:
            .scroll
        case .drag:
            .drag
        case .edgeSwipeLeft, .edgeSwipeRight, .edgeSwipeUp, .edgeSwipeDown,
             .leftEdgeForceTop, .leftEdgeForceMiddle, .leftEdgeForceBottom,
             .rightEdgeForceTop, .rightEdgeForceMiddle, .rightEdgeForceBottom,
             .topEdgeForceLeft, .topEdgeForceCenterLeft, .topEdgeForceCenterRight, .topEdgeForceRight,
             .bottomEdgeForceLeft, .bottomEdgeForceCenterLeft, .bottomEdgeForceCenterRight, .bottomEdgeForceRight:
            .edge
        }
    }
}

public extension TrackpadGestureKind {
    var isEdgeSwipeKind: Bool {
        switch self {
        case .edgeSwipeLeft, .edgeSwipeRight, .edgeSwipeUp, .edgeSwipeDown:
            true
        default:
            false
        }
    }

    var isSpecialPositionScopeKind: Bool {
        isEdgeSwipeKind || self == .longPress
    }

    var isOneFingerSpecialPositionKind: Bool {
        switch self {
        case .leftEdgeForceTop, .leftEdgeForceMiddle, .leftEdgeForceBottom,
             .topEdgeForceLeft, .topEdgeForceCenterLeft, .topEdgeForceRight,
             .bottomEdgeForceLeft, .bottomEdgeForceCenterLeft, .bottomEdgeForceRight:
            true
        default:
            false
        }
    }

    /// The 8 special (force) positions shown in edge settings (#27): single catalog
    /// replacing per-view tables in SettingsEdgeView/MiniTrackpadView/GestureCueView.
    public static let specialPositions: [TrackpadGestureKind] = [
        .leftEdgeForceTop, .leftEdgeForceBottom,
        .topEdgeForceLeft, .topEdgeForceCenterLeft, .topEdgeForceRight,
        .bottomEdgeForceLeft, .bottomEdgeForceCenterLeft, .bottomEdgeForceRight
    ]

    /// Fractional rect (x,y,w,h in 0...1) of this position on a mini trackpad, or nil.
    public var miniTrackpadRect: (x: Double, y: Double, w: Double, h: Double)? {
        switch self {
        case .leftEdgeForceTop: (0, 0, 0.25, 0.5)
        case .leftEdgeForceMiddle: (0, 0.25, 0.25, 0.5)
        case .leftEdgeForceBottom: (0, 0.5, 0.25, 0.5)
        case .rightEdgeForceTop: (0.75, 0, 0.25, 0.5)
        case .rightEdgeForceMiddle: (0.75, 0.25, 0.25, 0.5)
        case .rightEdgeForceBottom: (0.75, 0.5, 0.25, 0.5)
        case .topEdgeForceLeft: (0, 0, 0.33, 0.25)
        case .topEdgeForceCenterLeft: (0.33, 0, 0.34, 0.25)
        case .topEdgeForceCenterRight: (0.34, 0, 0.33, 0.25)
        case .topEdgeForceRight: (0.67, 0, 0.33, 0.25)
        case .bottomEdgeForceLeft: (0, 0.75, 0.33, 0.25)
        case .bottomEdgeForceCenterLeft: (0.33, 0.75, 0.34, 0.25)
        case .bottomEdgeForceCenterRight: (0.34, 0.75, 0.33, 0.25)
        case .bottomEdgeForceRight: (0.67, 0.75, 0.33, 0.25)
        case .edgeSwipeLeft: (0, 0, 0.35, 1)
        case .edgeSwipeRight: (0.65, 0, 0.35, 1)
        case .edgeSwipeUp: (0, 0, 1, 0.35)
        case .edgeSwipeDown: (0, 0.65, 1, 0.35)
        default: nil
        }
    }

    func scoped(to edgeGesture: TrackpadGestureID) -> TrackpadGestureID {
        TrackpadGestureID(
            fingerCount: edgeGesture.fingerCount,
            kind: self,
            edgeScope: edgeGesture.kind
        )
    }
}
