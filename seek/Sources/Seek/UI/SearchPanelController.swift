import AppKit
import AppzUI
import Combine
import SwiftUI

@MainActor
final class SearchPanelController {
    private static let maxWidth: CGFloat = 680

    private let viewModel: SearchViewModel
    private let panel = SearchPanel()
    private let hostingView: NSHostingView<SearchView>
    private var cancellables = Set<AnyCancellable>()
    private var keyMonitor: Any?
    private var panelWidth: CGFloat = 680
    private var topY: CGFloat = 0
    /// Tracks whether a dismissal is in progress so that `hide()` is idempotent.
    private var isDismissing = false

    var isVisible: Bool {
        panel.isVisible
    }

    init(viewModel: SearchViewModel) {
        self.viewModel = viewModel
        hostingView = NSHostingView(rootView: SearchView(viewModel: viewModel))
        hostingView.sizingOptions = []
        panel.contentView = hostingView

        panel.onDismiss = { [weak self] in self?.didDismiss() }
        viewModel.onLaunched = { [weak self] in self?.hide() }

        // Observe results, folderResults and isFolderMode for panel height
        viewModel.$results
            .sink { [weak self] results in
                guard let self, !self.viewModel.isFolderMode else { return }
                updateHeight(count: results.count)
            }
            .store(in: &cancellables)

        viewModel.$folderResults
            .sink { [weak self] folderResults in
                guard let self, self.viewModel.isFolderMode else { return }
                // hint row counts as 1 when results are empty
                let hint = folderHint(
                    query: self.viewModel.query,
                    isIndexing: self.viewModel.isFolderIndexing,
                    hasResults: !folderResults.isEmpty
                )
                let count = hint != nil ? 1 : folderResults.count
                updateHeight(count: count)
            }
            .store(in: &cancellables)

        viewModel.$query
            .sink { [weak self] query in
                guard let self, panel.isVisible else { return }
                if query.hasPrefix("/") {
                    // Recalculate in folder mode on every query change
                    let hint = folderHint(
                        query: query,
                        isIndexing: self.viewModel.isFolderIndexing,
                        hasResults: !self.viewModel.folderResults.isEmpty
                    )
                    let count = hint != nil ? 1 : self.viewModel.folderResults.count
                    updateHeight(count: count)
                }
            }
            .store(in: &cancellables)
    }

    func toggle() {
        if isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        isDismissing = false
        viewModel.reset()
        viewModel.refreshIndex()

        let visible = PanelFrameClamping.visibleFrame(near: NSEvent.mouseLocation)
        panelWidth = min(Self.maxWidth, visible.width - 40)
        topY = visible.maxY - visible.height * 0.22
        let height = PanelGeometry.panelHeight(resultCount: viewModel.results.count)
        panel.setFrame(
            NSRect(
                x: visible.midX - panelWidth / 2,
                y: PanelGeometry.panelOriginY(topY: topY, height: height),
                width: panelWidth,
                height: height
            ),
            display: true
        )

        installKeyMonitor()
        panel.makeKeyAndOrderFront(nil)
    }

    func hide() {
        guard !isDismissing else { return }
        isDismissing = true
        if panel.isVisible {
            panel.dismiss()
        } else {
            didDismiss()
        }
    }

    private func didDismiss() {
        removeKeyMonitor()
        viewModel.reset()
    }

    private func updateHeight(count: Int) {
        guard panel.isVisible else { return }
        let height = PanelGeometry.panelHeight(resultCount: count)
        panel.setFrame(
            NSRect(
                x: panel.frame.minX,
                y: PanelGeometry.panelOriginY(topY: topY, height: height),
                width: panelWidth,
                height: height
            ),
            display: true
        )
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let code = event.keyCode
            let commandDown = event.modifierFlags.contains(.command)
            let shiftDown = event.modifierFlags.contains(.shift)
            let handled = MainActor.assumeIsolated {
                self?.handleKey(code, commandModifier: commandDown, shiftModifier: shiftDown) ?? false
            }
            return handled ? nil : event
        }
    }

    private func removeKeyMonitor() {
        guard let monitor = keyMonitor else { return }
        NSEvent.removeMonitor(monitor)
        keyMonitor = nil
    }

    private func handleKey(_ code: UInt16, commandModifier: Bool, shiftModifier: Bool = false) -> Bool {
        let textSelected = (panel.firstResponder as? NSTextView)?.selectedRange().length ?? 0 > 0
        guard let cmd = SearchKeyCommand.command(
            keyCode: code,
            commandModifier: commandModifier,
            isFolderMode: viewModel.isFolderMode,
            hasTextSelection: textSelected,
            shiftModifier: shiftModifier
        ) else {
            return false
        }
        switch cmd {
        case .moveUp:
            viewModel.moveSelection(by: -1)
        case .moveDown:
            viewModel.moveSelection(by: 1)
        case let .confirm(withCommand):
            if withCommand {
                viewModel.revealSelected()
            } else {
                viewModel.launchSelected()
            }
        case .cancel:
            hide()
        case let .copyPath(quoted):
            viewModel.copySelectedPath(quoted: quoted)
            // Panel stays open — do not call hide()
        }
        return true
    }
}
