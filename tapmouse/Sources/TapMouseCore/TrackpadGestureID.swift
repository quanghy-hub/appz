import Foundation

public struct TrackpadGestureID: Codable, Hashable, Identifiable, Sendable {
    public var fingerCount: TrackpadFingerCount
    public var kind: TrackpadGestureKind
    public var edgeScope: TrackpadGestureKind?

    public init(fingerCount: TrackpadFingerCount, kind: TrackpadGestureKind, edgeScope: TrackpadGestureKind? = nil) {
        self.fingerCount = fingerCount
        self.kind = kind
        self.edgeScope = edgeScope
    }

    public var id: String {
        if let edgeScope {
            return "\(fingerCount.rawValue)-\(edgeScope.rawValue)-\(kind.rawValue)"
        }
        return "\(fingerCount.rawValue)-\(kind.rawValue)"
    }

    public var displayName: String {
        if let edgeScope {
            if kind.isOneFingerSpecialPositionKind {
                // Dùng tên vị trí ngắn gọn (không có hướng) để tránh lặp.
                // Ví dụ: "1 Finger Left Edge Top Swipe Right" thay vì
                //   "1 Finger Left Edge Swipe Right Top Swipe Right".
                let pos = TapMouseStrings.TrackpadGestureKinds.edgeForcePositionName(kind)
                switch edgeScope {
                case .edgeSwipeRight: return "\(fingerCount.displayName) \(pos) Swipe Right"
                case .edgeSwipeLeft: return "\(fingerCount.displayName) \(pos) Swipe Left"
                case .edgeSwipeUp: return "\(fingerCount.displayName) \(pos) Swipe Up"
                case .edgeSwipeDown: return "\(fingerCount.displayName) \(pos) Swipe Down"
                case .longPress: return "\(fingerCount.displayName) \(pos) Long Press"
                default: return "\(fingerCount.displayName) \(pos) \(edgeScope.displayName)"
                }
            }
            return "\(fingerCount.displayName) \(edgeScope.displayName) \(kind.displayName)"
        }
        return "\(fingerCount.displayName) \(kind.displayName)"
    }

    /// #39: `publicListener` mode deleted; capture mode no longer changes support.
    /// The `captureMode` parameter is retained for source compatibility and ignored.
    public func runtimeSupport(captureMode _: TrackpadCaptureMode) -> TrackpadRuntimeSupport {
        if isScopedEdgePosition {
            return .privateRawTouch
        }
        if edgeScope != nil {
            return .planned
        }

        switch (fingerCount, kind) {
        case (.two, .tap), (.two, .doubleTap),
             (.one, .tap), (.one, .doubleTap),
             (.one, .forceClick), (.one, .cornerTap),
             (.two, .longPress),
             (.three, .tap), (.three, .longPress),
             (.four, .tap), (.four, .longPress),
             (.one, .edgeSwipeLeft), (.one, .edgeSwipeRight), (.one, .edgeSwipeUp), (.one, .edgeSwipeDown),
             (.three, .edgeSwipeLeft), (.three, .edgeSwipeRight),
             (.four, .edgeSwipeLeft), (.four, .edgeSwipeRight),
             (.one, .leftEdgeForceTop), (.one, .leftEdgeForceMiddle), (.one, .leftEdgeForceBottom),
             (.one, .rightEdgeForceTop), (.one, .rightEdgeForceMiddle), (.one, .rightEdgeForceBottom),
             (.one, .topEdgeForceLeft), (.one, .topEdgeForceCenterLeft), (.one, .topEdgeForceCenterRight), (.one, .topEdgeForceRight),
             (.one, .bottomEdgeForceLeft), (.one, .bottomEdgeForceCenterLeft), (.one, .bottomEdgeForceCenterRight), (.one, .bottomEdgeForceRight):
            return .privateRawTouch
        case (.three, .swipeUp), (.three, .swipeDown), (.three, .swipeLeft), (.three, .swipeRight),
             (.four, .swipeUp), (.four, .swipeDown), (.four, .swipeLeft), (.four, .swipeRight):
            // #39: was `.systemOwned` only under publicListener; private mode handled it.
            return .privateRawTouch
        default:
            return .planned
        }
    }

    public func canRun(captureMode _: TrackpadCaptureMode) -> Bool {
        runtimeSupport(captureMode: .privateRawTouch).canRunWithPrivateRecognizer
    }

    public var isScopedEdgePosition: Bool {
        guard kind.isOneFingerSpecialPositionKind, let edgeScope else {
            return false
        }

        if edgeScope == .longPress {
            return fingerCount == .two
        }
        return fingerCount == .one && edgeScope.isEdgeSwipeKind
    }
}

public extension TrackpadGestureID {
    var nativeDefault: TrackpadNativeDefault? {
        TrackpadGestureCatalog.nativeDefault(for: self)
    }
}
