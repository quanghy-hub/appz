import AppKit
@testable import Seek
import Testing

@MainActor
struct SearchTextFieldTests {
    @Test func markedTextUpdatesCallback() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 40),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let view = SearchTextView(frame: NSRect(x: 0, y: 0, width: 280, height: 28))
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)

        var received: [String] = []
        view.onTextChange = { text in
            received.append(text)
        }

        view.setMarkedText(
            "zed",
            selectedRange: NSRange(location: 3, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )

        #expect(view.string == "zed")
        #expect(received.last == "zed")

        window.orderOut(nil)
    }

    @Test func pasteWithNewlinesIsSanitized() {
        let view = SearchTextView(frame: NSRect(x: 0, y: 0, width: 280, height: 28))
        view.insertText("a\nb", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(view.string == "a b")
    }
}
