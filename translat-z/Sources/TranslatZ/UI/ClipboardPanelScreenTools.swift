import AppKit
import AppzClipboard
import SwiftUI

extension ClipboardPanelView {
    func runScreenTool(
        _ tool: ClipboardScreenTool,
        capture: (@Sendable (ClipboardScreenTool) async -> (image: NSImage, data: Data?)?)? = nil,
        outputResolver: (@Sendable (ClipboardScreenTool, (image: NSImage, data: Data?)) async -> ClipboardScreenToolOutput?)? = nil,
        skipInteractiveWait: Bool = false
    ) {
        guard state.activeScreenTool == nil else { return }
        state.activeScreenTool = tool

        Task {
            await prepareForInteractiveScreenCapture(skipDelay: skipInteractiveWait)
            let captureResult: (image: NSImage, data: Data?)? = if let capture {
                await capture(tool)
            } else {
                await tool.captureContent()
            }
            guard let captureResult else {
                await MainActor.run {
                    (panel as? ClipboardPanel)?.resumeDismissalAfterScreenCapture()
                    panel?.makeKeyAndOrderFront(nil)
                    state.activeScreenTool = nil
                }
                return
            }

            let outputResult: ClipboardScreenToolOutput? = if let outputResolver {
                await outputResolver(tool, captureResult)
            } else {
                await tool.output(from: captureResult)
            }
            guard let output = outputResult else {
                await MainActor.run {
                    (panel as? ClipboardPanel)?.resumeDismissalAfterScreenCapture()
                    panel?.makeKeyAndOrderFront(nil)
                    state.activeScreenTool = nil
                }
                return
            }

            await MainActor.run {
                saveScreenToolOutput(output)
                (panel as? ClipboardPanel)?.resumeDismissalAfterScreenCapture()
                panel?.makeKeyAndOrderFront(nil)
                state.activeScreenTool = nil
            }
        }
    }

    @MainActor
    func prepareForInteractiveScreenCapture(skipDelay: Bool = false) async {
        (panel as? ClipboardPanel)?.suspendDismissalForScreenCapture()
        panel?.orderOut(nil)

        guard !skipDelay else { return }

        let deadline = Date().addingTimeInterval(UIConstants.Timing.buttonStateDeadline)
        while CGEventSource.buttonState(.hidSystemState, button: .left),
              Date() < deadline
        {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }

        try? await Task.sleep(nanoseconds: UIConstants.Timing.capturePrep)
    }

    func saveScreenToolOutput(_ output: ClipboardScreenToolOutput) {
        switch output {
        case let .text(text):
            clipboardManager.writeToClipboard(text)
            store.addOCRText(text)
        case let .image(image, data):
            let content = ClipboardContent.image(image, data)
            clipboardManager.writeToClipboard(content)
            store.add(content)
        }
    }
}
