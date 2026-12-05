import AppKit
import Testing

@Suite("TextInserter")
@MainActor
struct TextInserterTests {
    private func makePasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("DictationZTests-\(UUID().uuidString)"))
    }

    @Test("Clipboard đang giữ promised file thì snapshot trả nil để không phá clipboard")
    func rejectsPromisedItems() {
        let pasteboard = makePasteboard()
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString("file", forType: NSPasteboard.PasteboardType("com.apple.pasteboard.promised-file-url"))
        #expect(pasteboard.writeObjects([item]))

        #expect(TextInserter.snapshot(of: pasteboard) == nil)
    }

    @Test("Snapshot deep-copy nội dung text thường để restore được")
    func copiesPlainText() {
        let pasteboard = makePasteboard()
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString("xin chào", forType: .string)
        #expect(pasteboard.writeObjects([item]))

        let items = TextInserter.snapshot(of: pasteboard)
        #expect(items?.count == 1)
        #expect(items?.first?.string(forType: .string) == "xin chào")
    }
}
