import AppzUI
import Foundation

/// Centralized design tokens — eliminates magic numbers scattered across UI.
enum UIConstants {
    enum Panel {
        static let minWidth: CGFloat = AppzPanelMetrics.standardPopupWidth
        static let minHeight: CGFloat = AppzPanelMetrics.compactPanelHeight
        static let clipboardDefaultWidth: CGFloat = AppzPanelMetrics.utilityPanelWidth
        static let clipboardDefaultHeight: CGFloat = AppzPanelMetrics.utilityPanelHeight
        static let clipboardMinWidth: CGFloat = AppzPanelMetrics.standardPopupWidth
        static let clipboardMinHeight: CGFloat = 220
        static let debugWidth: CGFloat = 980
        static let debugHeight: CGFloat = 620
        static let debugCaptureWidth: CGFloat = 820
        static let debugCaptureHeight: CGFloat = 520
        static let settingsWidth: CGFloat = 560
        static let settingsHeight: CGFloat = 560
        static let actionWidth: CGFloat = 166
        static let actionHeight: CGFloat = 48
        static let previewWidth: CGFloat = 500
        static let previewHeight: CGFloat = 320
        static let defaultFallbackWidth: CGFloat = 1280
        static let defaultFallbackHeight: CGFloat = 800
        static let childOffset: CGFloat = 12
        static let previewOffset: CGFloat = 18
    }

    enum Opacity {
        static let hover: CGFloat = 0.08
        static let hoverLight: CGFloat = 0.045
        static let card: CGFloat = 0.055
        static let cardStrong: CGFloat = 0.06
        static let subtle: CGFloat = 0.035
        static let faint: CGFloat = 0.12
        static let buttonBackground: CGFloat = 0.07
    }

    enum Font {
        static let caption: CGFloat = 10
        static let small: CGFloat = 11
        static let body: CGFloat = 12
        static let row: CGFloat = 13
        static let title: CGFloat = 14
        static let headline: CGFloat = 15
    }

    enum Timing {
        static let clipboardPoll: TimeInterval = 0.5
        static let debounceTranslation: UInt64 = 500_000_000
        static let panelFit: UInt64 = 80_000_000
        static let copiedReset: TimeInterval = 1.2
        static let capturePrep: UInt64 = 120_000_000
        static let buttonStateDeadline: TimeInterval = 0.4
        static let longPress: TimeInterval = 0.45
        static let dragThreshold: CGFloat = 3
        static let sequentialPasteDelay: UInt64 = 80_000_000
        static let sequentialPasteGap: UInt64 = 180_000_000
        static let offlineBudgetMs: Int = 1200
    }

    enum Layout {
        static let cornerRadius: CGFloat = 12
        static let smallRadius: CGFloat = 8
        static let rowHeight: CGFloat = 36
        static let thumbnailWidth: CGFloat = 34
        static let thumbnailHeight: CGFloat = 26
        static let actionSlot: CGFloat = 28
        static let badgeWidth: CGFloat = 24
        static let badgeHeight: CGFloat = 22
        static let compositeBadgeWidth: CGFloat = 34
        static let compositeBadgeHeight: CGFloat = 30
    }
}
