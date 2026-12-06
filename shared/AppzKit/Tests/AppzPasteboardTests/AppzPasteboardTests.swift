import AppKit
import AppzPasteboard
import Testing

@Suite("AppzPasteboard")
struct AppzPasteboardTests {
    private func makePasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("AppzPasteboardTests-\(UUID().uuidString)"))
    }

    @Test("Clipboard đang giữ promised file thì snapshot trả nil để không phá clipboard")
    func rejectsPromisedItems() {
        let pasteboard = makePasteboard()
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString("file", forType: NSPasteboard.PasteboardType("com.apple.pasteboard.promised-file-url"))
        #expect(pasteboard.writeObjects([item]))

        #expect(AppzPasteboard.snapshot(of: pasteboard) == nil)
    }

    @Test("Snapshot deep-copy nội dung text thường để restore được")
    func copiesPlainText() {
        let pasteboard = makePasteboard()
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString("xin chào", forType: .string)
        #expect(pasteboard.writeObjects([item]))

        let items = AppzPasteboard.snapshot(of: pasteboard)
        #expect(items?.count == 1)
        #expect(items?.first?.string(forType: .string) == "xin chào")
    }

    @Test("Ghi text có marker rồi owns trả true; clipboard bị thay thì owns trả false")
    func markerOwnership() throws {
        let pasteboard = makePasteboard()
        let marker = AppzPasteboardMarker(type: NSPasteboard.PasteboardType("com.appz.tests.marker"), value: "1")
        let saved = try #require(AppzPasteboard.snapshot(of: pasteboard))
        let changeCount = try #require(AppzPasteboard.writeText("nội dung", marker: marker, saving: saved, to: pasteboard))

        #expect(AppzPasteboard.owns(pasteboard, changeCount: changeCount, marker: marker))
        #expect(pasteboard.string(forType: .string) == "nội dung")

        pasteboard.clearContents()
        pasteboard.setString("user copy thứ khác", forType: .string)
        #expect(!AppzPasteboard.owns(pasteboard, changeCount: changeCount, marker: marker))
    }

    @Test("Restore ghi lại đúng nội dung cũ")
    func restoresSnapshot() throws {
        let pasteboard = makePasteboard()
        pasteboard.clearContents()
        pasteboard.setString("bản gốc", forType: .string)
        let saved = try #require(AppzPasteboard.snapshot(of: pasteboard))

        _ = AppzPasteboard.writeText("tạm", saving: saved, to: pasteboard)
        #expect(AppzPasteboard.restore(saved, to: pasteboard))
        #expect(pasteboard.string(forType: .string) == "bản gốc")
    }
}
