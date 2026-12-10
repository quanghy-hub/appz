import AppKit
import AppzUI

/// Pure functions for search-panel frame arithmetic.
///
/// Seek-specific panel metrics (header/row heights) stay local: `AppzPanelMetrics` has no
/// equivalents for them and their values are pinned by `PanelGeometryTests`. Values that do
/// have a shared token are backed by it (`AppzPanelMetrics` / `AppzSettingsMetrics`).
enum PanelGeometry {
    static let headerHeight: CGFloat = 56
    static let rowHeight: CGFloat = 44
    /// Shared 28pt action-row height (`AppzPanelMetrics.actionSlotHeight`).
    static let footerHeight: CGFloat = AppzPanelMetrics.actionSlotHeight
    static let rowListPadding: CGFloat = 12 // bottom padding inside the list
    static let dividerHeight: CGFloat = 1
    static let maxVisibleRows: Int = 10
    /// Shared 28pt action-row height (`AppzPanelMetrics.actionSlotHeight`).
    static let statusRowHeight: CGFloat = AppzPanelMetrics.actionSlotHeight
    static let contentHorizontalPadding: CGFloat = 16
    static let rowHorizontalPadding: CGFloat = 10
    static let listPadding: CGFloat = 6
    static let cornerRadius: CGFloat = 14
    /// 24pt minimum hit target (shared UI convention; no `AppzPanelMetrics` token for it).
    static let copyButtonSize: CGFloat = 24
    static let copyButtonReserve: CGFloat = 64
    /// Widest the panel gets: the shared detail-column width (`AppzSettingsMetrics.detailMaxWidth` = 680).
    static let maxPanelWidth: CGFloat = AppzSettingsMetrics.detailMaxWidth

    /// Height of the floating panel for a given result count.
    /// - 0 results → header only
    /// - 1+ results → header + divider + rows + padding + footer
    static func panelHeight(resultCount: Int) -> CGFloat {
        guard resultCount > 0 else { return headerHeight }
        return headerHeight
            + dividerHeight
            + CGFloat(resultCount) * rowHeight
            + rowListPadding
            + footerHeight
    }

    /// Height of the floating panel clamped to at most `maxVisibleRows`.
    static func clampedPanelHeight(resultCount: Int) -> CGFloat {
        panelHeight(resultCount: min(resultCount, maxVisibleRows))
    }

    /// Height used by the live panel: the empty state occupies one row and the status row is
    /// always reserved, so a scan error or launch failure never resizes the panel mid-interaction.
    static func bodyPanelHeight(resultCount: Int) -> CGFloat {
        clampedPanelHeight(resultCount: max(resultCount, 1)) + statusRowHeight
    }

    /// Y origin of the panel frame given the top anchor and the computed height,
    /// clamped so the panel never goes below `minY`.
    static func panelOriginY(topY: CGFloat, height: CGFloat, minY: CGFloat = 0) -> CGFloat {
        max(minY, topY - height)
    }
}
