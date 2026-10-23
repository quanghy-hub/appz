import AppKit
import AppzUI
import Combine
import SwiftUI

@MainActor
final class SearchPanelController {
    private static let headerHeight: CGFloat = 56
    private static let rowHeight: CGFloat = 44
    private static let maxWidth: CGFloat = 680
    private static let footerHeight: CGFloat = 28

    private let viewModel: SearchViewModel
    private let panel = SearchPanel()
    private let hostingView: NSHostingView<SearchView>
    private var cancellables = Set<AnyCancellable>()
    private var keyMonitor: Any?
    private var panelWidth: CGFloat = 680
    private var topY: CGFloat = 0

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
        viewModel.$results
            .sink { [weak self] results in self?.updateHeight(count: results.count) }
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
        viewModel.reset()
        viewModel.refreshIndex()

        let visible = PanelFrameClamping.visibleFrame(near: NSEvent.mouseLocation)
        panelWidth = min(Self.maxWidth, visible.width - 40)
        topY = visible.maxY - visible.height * 0.22
        let height = frameHeight(count: viewModel.results.count)
        panel.setFrame(
            NSRect(
                x: visible.midX - panelWidth / 2,
                y: topY - height,
                width: panelWidth,
                height: height
            ),
            display: true
        )

        installKeyMonitor()
        panel.makeKeyAndOrderFront(nil)
    }

    func hide() {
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
        let height = frameHeight(count: count)
        panel.setFrame(
            NSRect(x: panel.frame.minX, y: topY - height, width: panelWidth, height: height),
            display: true
        )
    }

    private func frameHeight(count: Int) -> CGFloat {
        count == 0
            ? Self.headerHeight
            : Self.headerHeight + 1 + CGFloat(count) * Self.rowHeight + 12 + Self.footerHeight
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let code = event.keyCode
            let command = event.modifierFlags.contains(.command)
            let handled = MainActor.assumeIsolated { self?.handleKey(code, command: command) ?? false }
            return handled ? nil : event
        }
    }

    private func removeKeyMonitor() {
        guard let monitor = keyMonitor else { return }
        NSEvent.removeMonitor(monitor)
        keyMonitor = nil
    }

    private func handleKey(_ code: UInt16, command: Bool) -> Bool {
        switch code {
        case 126: viewModel.moveSelection(by: -1)
        case 125: viewModel.moveSelection(by: 1)
        case 36, 76:
            if command {
                viewModel.revealSelected()
            } else {
                viewModel.launchSelected()
            }
        case 53: hide()
        default: return false
        }
        return true
    }
}
