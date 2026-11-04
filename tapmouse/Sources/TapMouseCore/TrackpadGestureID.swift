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
                switch edgeScope {
                case .edgeSwipeRight: return "\(fingerCount.displayName) \(kind.displayName) Swipe Right"
                case .edgeSwipeLeft: return "\(fingerCount.displayName) \(kind.displayName) Swipe Left"
                case .edgeSwipeUp: return "\(fingerCount.displayName) \(kind.displayName) Swipe Up"
                case .edgeSwipeDown: return "\(fingerCount.displayName) \(kind.displayName) Swipe Down"
                case .longPress: return "\(fingerCount.displayName) \(kind.displayName) Long Press"
                default: return "\(fingerCount.displayName) \(kind.displayName) \(edgeScope.displayName)"
                }
            }
            return "\(fingerCount.displayName) \(edgeScope.displayName) \(kind.displayName)"
        }
        return "\(fingerCount.displayName) \(kind.displayName)"
    }

    public var publicRuntimeSupport: TrackpadRuntimeSupport {
        runtimeSupport(captureMode: .publicListener)
    }

    public func runtimeSupport(captureMode: TrackpadCaptureMode) -> TrackpadRuntimeSupport {
        if isScopedEdgePosition {
            if captureMode == .privateRawTouch {
                return .privateRawTouch
            }
            return .planned
        }
        if edgeScope != nil {
            return .planned
        }

        switch (fingerCount, kind) {
        case (.two, .tap), (.two, .doubleTap):
            if captureMode == .privateRawTouch {
                return .privateRawTouch
            }
            return .planned
        case (.one, .tap), (.one, .doubleTap),
             (.one, .forceClick), (.one, .cornerTap),
             (.two, .longPress),
             (.three, .tap), (.three, .longPress),
             (.four, .tap), (.four, .longPress):
            if captureMode == .privateRawTouch {
                return .privateRawTouch
            }
            return .planned
        case (.three, .swipeUp), (.three, .swipeDown), (.three, .swipeLeft), (.three, .swipeRight),
             (.four, .swipeUp), (.four, .swipeDown), (.four, .swipeLeft), (.four, .swipeRight):
            if captureMode == .privateRawTouch {
                return .privateRawTouch
            }
            return .systemOwned
        case (.one, .edgeSwipeLeft), (.one, .edgeSwipeRight), (.one, .edgeSwipeUp), (.one, .edgeSwipeDown),
             (.three, .edgeSwipeLeft), (.three, .edgeSwipeRight),
             (.four, .edgeSwipeLeft), (.four, .edgeSwipeRight),
             (.one, .leftEdgeForceTop), (.one, .leftEdgeForceMiddle), (.one, .leftEdgeForceBottom),
             (.one, .rightEdgeForceTop), (.one, .rightEdgeForceMiddle), (.one, .rightEdgeForceBottom),
             (.one, .topEdgeForceLeft), (.one, .topEdgeForceCenterLeft), (.one, .topEdgeForceCenterRight), (.one, .topEdgeForceRight),
             (.one, .bottomEdgeForceLeft), (.one, .bottomEdgeForceCenterLeft), (.one, .bottomEdgeForceCenterRight), (.one, .bottomEdgeForceRight):
            if captureMode == .privateRawTouch {
                return .privateRawTouch
            }
            return .planned
        default:
            return .planned
        }
    }

    public func canRun(captureMode: TrackpadCaptureMode) -> Bool {
        let support = runtimeSupport(captureMode: captureMode)
        switch captureMode {
        case .publicListener:
            return support.canRunWithPublicListener
        case .privateRawTouch:
            return support.canRunWithPrivateRecognizer
        }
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
