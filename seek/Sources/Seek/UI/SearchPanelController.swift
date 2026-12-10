import AppKit
import AppzUI
import Combine
import SwiftUI

@MainActor
final class SearchPanelController {
    private static let maxWidth: CGFloat = PanelGeometry.maxPanelWidth

    private let viewModel: SearchViewModel
    private let panel = SearchPanel()
    private let hostingView: NSHostingView<SearchView>
    private var cancellables = Set<AnyCancellable>()
    private var keyMonitor: Any?
    private var panelWidth: CGFloat = PanelGeometry.maxPanelWidth
    private var topY: CGFloat = 0
    /// Tracks whether a dismissal is in progress so that `hide()` is idempotent.
    private var isDismissing = false
    private let inputGuard = ASCIIInputGuard()
    private var reassertTask: Task<Void, Never>?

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
            .combineLatest(viewModel.$folderResults)
            .sink { [weak self] results, folders in
                guard let self else { return }
                updateHeight(count: self.viewModel.isFolderMode ? folders.count : results.count)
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
        // A panel opened after a pause must see apps installed in the meantime.
        viewModel.invalidateAppRefreshCooldown()
        viewModel.refreshIndex()

        let visible = PanelFrameClamping.visibleFrame(near: NSEvent.mouseLocation)
        panelWidth = min(Self.maxWidth, visible.width - 40)
        topY = visible.maxY - visible.height * 0.22
        let count = viewModel.isFolderMode ? viewModel.folderResults.count : viewModel.results.count
        let height = PanelGeometry.bodyPanelHeight(resultCount: count)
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
        inputGuard.engage()
        scheduleInputSourceReassert()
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
        reassertTask?.cancel()
        reassertTask = nil
        removeKeyMonitor()
        // Stop any in-flight fd scan (and its child process) once the panel is gone.
        viewModel.cancelScans()
        viewModel.reset()
        inputGuard.release()
    }

    /// Restores the input source and stops background work before the process exits.
    func shutdown() {
        reassertTask?.cancel()
        reassertTask = nil
        removeKeyMonitor()
        viewModel.cancelScans()
        inputGuard.release()
        if panel.isVisible {
            panel.dismiss()
        }
    }

    private func scheduleInputSourceReassert() {
        reassertTask?.cancel()
        reassertTask = Task { [weak self] in
            // The input method can take over again right after the panel gains
            // focus, so check twice shortly after showing.
            for delay in [200, 500] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled else { return }
                self?.inputGuard.verifyEngaged()
            }
        }
    }

    private func updateHeight(count: Int) {
        guard panel.isVisible else { return }
        let height = PanelGeometry.bodyPanelHeight(resultCount: count)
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

    private func handleKey(_ code: UInt16, commandModifier: Bool, shiftModifier: Bool) -> Bool {
        guard let cmd = SearchKeyCommand.command(
            keyCode: code,
            commandModifier: commandModifier,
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
        case let .copyPath(quoted):
            guard viewModel.isFolderMode else { return false }
            viewModel.copySelectedPath(quoted: quoted)
        case .cancel:
            hide()
        }
        return true
    }
}
