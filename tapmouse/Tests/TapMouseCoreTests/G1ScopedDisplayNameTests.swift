@testable import TapMouseCore
import XCTest

/// G1: Kiểm tra rằng displayName của TrackpadGestureID cho gestures
/// scoped one-finger special KHÔNG lặp lại tên hướng từ kind.displayName.
final class G1ScopedDisplayNameTests: XCTestCase {
    /// Chỉ các kind thuộc isOneFingerSpecialPositionKind (9 loại)
    private let specialKinds: [TrackpadGestureKind] = [
        .leftEdgeForceTop, .leftEdgeForceMiddle, .leftEdgeForceBottom,
        .topEdgeForceLeft, .topEdgeForceCenterLeft, .topEdgeForceRight,
        .bottomEdgeForceLeft, .bottomEdgeForceCenterLeft, .bottomEdgeForceRight
    ]

    private let edgeScopes: [TrackpadGestureKind] = [
        .edgeSwipeRight, .edgeSwipeLeft, .edgeSwipeUp, .edgeSwipeDown, .longPress
    ]

    // G1a: displayName với edgeScope không được chứa tên hướng lặp 2 lần.
    // Trước khi fix: "Left Edge Swipe Right Top Swipe Right" chứa "Swipe Right" 2 lần.
    func testNoDoubleDirectionInScopedDisplayName() {
        let swipeWords = ["Swipe Right", "Swipe Left", "Swipe Up", "Swipe Down"]
        for kind in specialKinds {
            for scope in edgeScopes {
                let id = TrackpadGestureID(fingerCount: .one, kind: kind, edgeScope: scope)
                let name = id.displayName
                for word in swipeWords {
                    let count = name.components(separatedBy: word).count - 1
                    XCTAssertLessThanOrEqual(
                        count, 1,
                        "'\(word)' xuất hiện \(count) lần trong '\(name)' (kind=\(kind), scope=\(scope))"
                    )
                }
            }
        }
    }

    // G1b: Tên phải unique trong cùng scope direction
    func testUniqueDisplayNamesPerEdgeScope() {
        for scope in edgeScopes {
            var seen = Set<String>()
            for kind in specialKinds {
                let id = TrackpadGestureID(fingerCount: .one, kind: kind, edgeScope: scope)
                let name = id.displayName
                XCTAssertFalse(
                    seen.contains(name),
                    "Tên trùng '\(name)' khi scope=\(scope), kind=\(kind)"
                )
                seen.insert(name)
            }
        }
    }

    // G1c: Tên phải kết thúc bằng "Swipe Right/Left/Up/Down" hoặc "Long Press" tương ứng scope
    func testScopeSuffixIsCorrect() {
        let scopeSuffix: [(TrackpadGestureKind, String)] = [
            (.edgeSwipeRight, "Swipe Right"),
            (.edgeSwipeLeft, "Swipe Left"),
            (.edgeSwipeUp, "Swipe Up"),
            (.edgeSwipeDown, "Swipe Down"),
            (.longPress, "Long Press")
        ]
        for kind in specialKinds {
            for (scope, suffix) in scopeSuffix {
                let id = TrackpadGestureID(fingerCount: .one, kind: kind, edgeScope: scope)
                let name = id.displayName
                XCTAssertTrue(
                    name.hasSuffix(suffix),
                    "Tên '\(name)' phải kết thúc bằng '\(suffix)' (kind=\(kind), scope=\(scope))"
                )
            }
        }
    }

    // G1d: Kiểm tra cụ thể một số tên không chứa "swipe" dư trong phần position
    func testConcretePositionNamesDoNotRepeat() {
        let cases: [(TrackpadGestureKind, TrackpadGestureKind, String)] = [
            (.leftEdgeForceTop, .edgeSwipeRight, "1 Finger Left Edge Top Swipe Right"),
            (.leftEdgeForceMiddle, .edgeSwipeRight, "1 Finger Left Edge Middle Swipe Right"),
            (.leftEdgeForceBottom, .edgeSwipeRight, "1 Finger Left Edge Bottom Swipe Right"),
            (.topEdgeForceLeft, .edgeSwipeDown, "1 Finger Top Edge Left Swipe Down"),
            (.topEdgeForceCenterLeft, .edgeSwipeDown, "1 Finger Top Edge Center Left Swipe Down"),
            (.topEdgeForceRight, .edgeSwipeDown, "1 Finger Top Edge Right Swipe Down"),
            (.bottomEdgeForceLeft, .edgeSwipeUp, "1 Finger Bottom Edge Left Swipe Up"),
            (.bottomEdgeForceCenterLeft, .edgeSwipeUp, "1 Finger Bottom Edge Center Left Swipe Up"),
            (.bottomEdgeForceRight, .edgeSwipeUp, "1 Finger Bottom Edge Right Swipe Up"),
            (.leftEdgeForceTop, .longPress, "1 Finger Left Edge Top Long Press")
        ]
        for (kind, scope, expected) in cases {
            let id = TrackpadGestureID(fingerCount: .one, kind: kind, edgeScope: scope)
            XCTAssertEqual(id.displayName, expected, "kind=\(kind), scope=\(scope)")
        }
    }
}
