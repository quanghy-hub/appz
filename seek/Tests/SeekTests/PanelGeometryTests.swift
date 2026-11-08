import AppKit
import Testing

@Suite("PanelGeometry")
struct PanelGeometryTests {
    // MARK: - panelHeight

    @Test func zeroResultsReturnsHeaderOnly() {
        #expect(PanelGeometry.panelHeight(resultCount: 0) == PanelGeometry.headerHeight)
    }

    @Test func oneResultIncludesHeaderDividerRowPaddingFooter() {
        let expected: CGFloat = PanelGeometry.headerHeight
            + PanelGeometry.dividerHeight
            + 1 * PanelGeometry.rowHeight
            + PanelGeometry.rowListPadding
            + PanelGeometry.footerHeight
        #expect(PanelGeometry.panelHeight(resultCount: 1) == expected)
    }

    @Test func maxRowsFiveDerivedFromNamedConstants() {
        // Derive from named constants so the test stays in sync automatically.
        let count = 5
        let expected: CGFloat = PanelGeometry.headerHeight
            + PanelGeometry.dividerHeight
            + CGFloat(count) * PanelGeometry.rowHeight
            + PanelGeometry.rowListPadding
            + PanelGeometry.footerHeight
        #expect(PanelGeometry.panelHeight(resultCount: count) == expected)
    }

    @Test func maxRowsFivePinnedLiterals() {
        // Characterisation test: pins the current concrete UI values.
        // headerHeight=56, dividerHeight=1, rowHeight=44, rowListPadding=12, footerHeight=28
        let count = 5
        let expected: CGFloat = 56 + 1 + CGFloat(count) * 44 + 12 + 28 // = 317
        #expect(PanelGeometry.panelHeight(resultCount: count) == expected)
    }

    @Test func manyResultsScalesLinearly() {
        let h10 = PanelGeometry.panelHeight(resultCount: 10)
        let h11 = PanelGeometry.panelHeight(resultCount: 11)
        #expect(h11 - h10 == PanelGeometry.rowHeight)
    }

    @Test func headerHeightConstantIs56() {
        #expect(PanelGeometry.headerHeight == 56)
    }

    @Test func rowHeightConstantIs44() {
        #expect(PanelGeometry.rowHeight == 44)
    }

    @Test func footerHeightConstantIs28() {
        #expect(PanelGeometry.footerHeight == 28)
    }

    // MARK: - panelOriginY

    @Test func originYIsTopMinusHeight() {
        #expect(PanelGeometry.panelOriginY(topY: 800, height: 300) == 500)
    }

    @Test func originYClampedWhenBelowZero() {
        #expect(PanelGeometry.panelOriginY(topY: 100, height: 400) == 0)
    }

    @Test func originYClampedToCustomMinY() {
        #expect(PanelGeometry.panelOriginY(topY: 200, height: 300, minY: 50) == 50)
    }

    @Test func originYExactlyAtMinYIsNotClamped() {
        // topY - height == minY → no clamping needed
        #expect(PanelGeometry.panelOriginY(topY: 350, height: 300, minY: 50) == 50)
    }

    @Test func originYAboveMinYPassesThrough() {
        #expect(PanelGeometry.panelOriginY(topY: 500, height: 100, minY: 50) == 400)
    }
}
