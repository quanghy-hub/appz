import AppzUI
import Foundation

/// Design tokens shared across TranslatZ UI.
///
/// Only values used by more than one view (or by a view and its window sizing) live here;
/// one-off sizes stay next to the view that owns them so this file never becomes a graveyard
/// of unused constants.
enum UIConstants {
    enum Panel {
        static let minWidth: CGFloat = AppzPanelMetrics.standardPopupWidth
        static let minHeight: CGFloat = AppzPanelMetrics.compactPanelHeight
        static let clipboardDefaultWidth: CGFloat = 440
        static let clipboardDefaultHeight: CGFloat = 520
        static let clipboardMinWidth: CGFloat = 360
        static let clipboardMinHeight: CGFloat = 320
        static let debugWidth: CGFloat = 980
        static let debugHeight: CGFloat = 620
        static let settingsWidth: CGFloat = AppzPanelMetrics.standardSettingsWidth
        static let settingsHeight: CGFloat = AppzPanelMetrics.standardSettingsHeight
        static let actionWidth: CGFloat = 166
        static let actionHeight: CGFloat = 48
        static let actionErrorWidth: CGFloat = 260
        static let actionErrorHeight: CGFloat = 96
        static let previewWidth: CGFloat = 500
        static let previewHeight: CGFloat = 320
        static let defaultFallbackWidth: CGFloat = 1280
        static let defaultFallbackHeight: CGFloat = 800
    }

    enum Timing {
        static let clipboardPoll: TimeInterval = 0.5
        static let debounceTranslation: UInt64 = 500_000_000
        static let panelFit: UInt64 = 80_000_000
        static let copiedReset: TimeInterval = 1.2
        static let actionPanelAutoHide: TimeInterval = 8
        static let linkToastDuration: TimeInterval = 10
        static let capturePrep: UInt64 = 120_000_000
        static let buttonStateDeadline: TimeInterval = 0.4
        static let longPress: TimeInterval = 0.45
        static let dragThreshold: CGFloat = 3
        static let sequentialPasteDelay: UInt64 = 80_000_000
        static let sequentialPasteGap: UInt64 = 180_000_000
    }

    enum Layout {
        static let cornerRadius: CGFloat = 12
        static let smallRadius: CGFloat = 8
        /// Smallest tappable control: the shared 24pt minimum hit target for icon buttons and chips.
        static let minimumHitTarget: CGFloat = 24
    }
}
