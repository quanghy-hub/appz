import AppKit

/// Pure functions for search-panel frame arithmetic.
/// All numbers match the constants in `SearchPanelController`.
enum PanelGeometry {
    static let headerHeight: CGFloat = 56
    static let rowHeight: CGFloat = 44
    static let footerHeight: CGFloat = 28
    static let rowListPadding: CGFloat = 12 // bottom padding inside the list
    static let dividerHeight: CGFloat = 1
    static let maxVisibleRows: Int = 10
    static let statusRowHeight: CGFloat = 28
    static let contentHorizontalPadding: CGFloat = 16
    static let rowHorizontalPadding: CGFloat = 10
    static let listPadding: CGFloat = 6
    static let cornerRadius: CGFloat = 14
    static let copyButtonSize: CGFloat = 24
    static let copyButtonReserve: CGFloat = 64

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
