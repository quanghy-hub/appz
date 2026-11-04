@testable import TapMouseCore
import XCTest

/// G3: TrackpadSettings.mapping(for:) — khi query edgeScope == nil,
/// nhánh fallback không được khớp mapping có edgeScope != nil.
final class G3MappingLookupFallbackTests: XCTestCase {
    /// Tạo TrackpadSettings với mappings tuỳ ý (không qua normalizedForAllTrackpadGestures)
    /// để kiểm tra logic fallback thuần tuý.
    private func makeSettings(mappings: [TrackpadGestureMapping]) -> TrackpadSettings {
        // Inject mappings thô vào TrackpadSettings để test fallback path không qua normalization.
        var settings = TrackpadSettings.default
        settings.mappings = mappings
        return settings
    }

    // G3a: query không có edgeScope, chỉ có mapping CÓ edgeScope → phải trả nil (không được fallback sai)
    // Kiểm tra bằng cách inject thẳng vào mappings để exact match không tìm thấy unscoped entry.
    func testUnscopedQueryDoesNotMatchScopedMappingWhenNoUnscopedExists() {
        let scopedGesture = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: .edgeSwipeRight)
        let scopedMapping = TrackpadGestureMapping(
            gesture: scopedGesture,
            enabled: true,
            action: .catalogAction(actionId: "mission_control")
        )
        // Chỉ có scoped mapping, không có unscoped
        let settings = makeSettings(mappings: [scopedMapping])

        let unscopedQuery = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: nil)
        let result = settings.mapping(for: unscopedQuery)

        // Sau khi fix: phải trả nil (không được fallback sang scoped mapping)
        XCTAssertNil(result,
                     "mapping(for:) với query unscoped không được trả scoped mapping khi không có unscoped entry")
    }

    // G3b: query không có edgeScope, có mapping unscoped → phải trả đúng mapping unscoped
    func testUnscopedQueryMatchesUnscopedMapping() {
        var settings = TrackpadSettings.default
        let unscopedGesture = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: nil)
        let action = UserAction.catalogAction(actionId: "show_desktop")
        settings.upsertMapping(gesture: unscopedGesture, enabled: true, action: action)

        let result = settings.mapping(for: unscopedGesture)
        XCTAssertNotNil(result)
        XCTAssertNil(result?.gesture.edgeScope, "Kết quả phải là mapping unscoped")
        XCTAssertEqual(result?.action, action)
    }

    // G3c: exact match scoped vẫn hoạt động bình thường
    func testScopedQueryExactMatch() {
        var settings = TrackpadSettings.default
        let scopedGesture = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: .edgeSwipeRight)
        let action = UserAction.catalogAction(actionId: "mission_control")
        settings.upsertMapping(gesture: scopedGesture, enabled: true, action: action)

        let result = settings.mapping(for: scopedGesture)
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.gesture.edgeScope, .edgeSwipeRight)
        XCTAssertEqual(result?.action, action)
    }

    // G3d: scoped query falls back to unscoped (hành vi hiện tại — lines 237-240)
    func testScopedQueryFallsBackToUnscopedMapping() {
        var settings = TrackpadSettings.default
        let unscopedGesture = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: nil)
        let action = UserAction.catalogAction(actionId: "show_desktop")
        settings.upsertMapping(gesture: unscopedGesture, enabled: true, action: action)

        // Query với scoped, chỉ có unscoped trong catalog → phải fallback đúng
        let scopedQuery = TrackpadGestureID(fingerCount: .one, kind: .leftEdgeForceTop, edgeScope: .edgeSwipeRight)
        let result = settings.mapping(for: scopedQuery)
        XCTAssertNotNil(result, "Scoped query phải fallback sang unscoped khi không có exact scoped match")
        XCTAssertNil(result?.gesture.edgeScope, "Fallback mapping phải là unscoped")
    }
}
