import AppKit
import SwiftUI

extension ClipboardPanelView {
    func runScreenTool(_ tool: ClipboardScreenTool) {
        guard activeScreenTool == nil else { return }
        activeScreenTool = tool

        Task {
            await prepareForInteractiveScreenCapture()
            guard let capture = await tool.captureContent(),
                  let output = await tool.output(from: capture)
            else {
                await MainActor.run {
                    (panel as? ClipboardPanel)?.resumeDismissalAfterScreenCapture()
                    panel?.makeKeyAndOrderFront(nil)
                    activeScreenTool = nil
                }
                return
            }

            await MainActor.run {
                saveScreenToolOutput(output)
                (panel as? ClipboardPanel)?.resumeDismissalAfterScreenCapture()
                panel?.makeKeyAndOrderFront(nil)
                activeScreenTool = nil
            }
        }
    }

    private func prepareForInteractiveScreenCapture() async {
        await MainActor.run {
            (panel as? ClipboardPanel)?.suspendDismissalForScreenCapture()
            panel?.orderOut(nil)
        }

        let deadline = Date().addingTimeInterval(0.4)
        while CGEventSource.buttonState(.hidSystemState, button: .left),
              Date() < deadline
        {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }

        try? await Task.sleep(nanoseconds: 120_000_000)
    }

    private func saveScreenToolOutput(_ output: ClipboardScreenToolOutput) {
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
