import AppKit
import AppzUI
import Combine
import SwiftUI

@MainActor
final class SearchPanelController {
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
            .sink { [weak self] _, _ in self?.updateHeight() }
            .store(in: &cancellables)
        // Scan-state / status changes do not publish through $results, but they do
        // change whether the status row (and therefore the panel height) is needed.
        viewModel.objectWillChange
            .sink { [weak self] _ in self?.updateHeight() }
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
        // Drop the scan cooldown so apps installed/removed while the panel was hidden
        // are picked up on this opening instead of up to `minRefreshInterval` later.
        viewModel.invalidateAppRefreshCooldown()
        viewModel.refreshIndex()

        let visible = PanelFrameClamping.visibleFrame(near: NSEvent.mouseLocation)
        panelWidth = min(PanelGeometry.maxPanelWidth, visible.width - PanelGeometry.screenHorizontalMargin)
        topY = visible.maxY - visible.height * PanelGeometry.topAnchorFraction
        let height = PanelGeometry.bodyPanelHeight(resultCount: visibleResultCount, hasStatus: hasStatusText)
        lastHeightInputs = (count: visibleResultCount, hasStatus: hasStatusText)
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

    private var visibleResultCount: Int {
        viewModel.isFolderMode ? viewModel.folderResults.count : viewModel.results.count
    }

    /// Same source as the status row itself (`SearchViewModel.statusText`).
    private var hasStatusText: Bool {
        viewModel.statusText != nil
    }

    /// Last (count, hasStatus) pair the panel was sized for; arrow-key moves and other
    /// `objectWillChange` noise must not re-frame the panel.
    private var lastHeightInputs: (count: Int, hasStatus: Bool)?

    private func updateHeight() {
        guard panel.isVisible else { return }
        let inputs = (count: visibleResultCount, hasStatus: hasStatusText)
        if let last = lastHeightInputs, last.count == inputs.count, last.hasStatus == inputs.hasStatus {
            return
        }
        lastHeightInputs = inputs
        let height = PanelGeometry.bodyPanelHeight(resultCount: inputs.count, hasStatus: inputs.hasStatus)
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
