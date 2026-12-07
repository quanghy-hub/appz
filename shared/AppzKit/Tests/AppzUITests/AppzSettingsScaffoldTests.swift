import AppzUI
import Testing

@Suite("AppzSettingsMetrics")
struct AppzSettingsScaffoldTests {
    @Test
    func metricsArePositive() {
        #expect(AppzSettingsMetrics.sidebarMinWidth > 0)
        #expect(AppzSettingsMetrics.sidebarIdealWidth > 0)
        #expect(AppzSettingsMetrics.sidebarMaxWidth > 0)
        #expect(AppzSettingsMetrics.detailPadding > 0)
        #expect(AppzSettingsMetrics.detailMaxWidth > 0)
        #expect(AppzSettingsMetrics.sectionSpacing > 0)
        #expect(AppzSettingsMetrics.rowSpacing > 0)
        #expect(AppzSettingsMetrics.cardCornerRadius > 0)
        #expect(AppzSettingsMetrics.rowLabelWidth > 0)
    }

    @Test
    func sidebarWidthsAreOrdered() {
        #expect(AppzSettingsMetrics.sidebarMinWidth <= AppzSettingsMetrics.sidebarIdealWidth)
        #expect(AppzSettingsMetrics.sidebarIdealWidth <= AppzSettingsMetrics.sidebarMaxWidth)
    }

    @Test
    func detailMaxWidthFitsPadding() {
        #expect(AppzSettingsMetrics.detailMaxWidth >= AppzSettingsMetrics.detailPadding)
    }
}
