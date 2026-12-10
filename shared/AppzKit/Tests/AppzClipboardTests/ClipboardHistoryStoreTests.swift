import AppzClipboard
import Foundation
import Testing

@Suite("AppzClipboard ClipboardHistoryStore")
struct ClipboardHistoryStoreTests {
    // MARK: - Helpers

    private func temporaryDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppzClipboardTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @MainActor
    private func makeStore(limit: Int = 100) -> (store: ClipboardHistoryStore, directory: URL) {
        let directory = temporaryDirectory()
        return (ClipboardHistoryStore(limit: limit, storageDirectory: directory), directory)
    }

    private func removeDirectory(_ directory: URL) {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Waits until the clock moves past the newest stored timestamp so sequentially
    /// added items get distinct timestamps and newest-first ordering is deterministic
    /// instead of depending on clock resolution.
    @MainActor
    private func waitForDistinctTimestamp(in store: ClipboardHistoryStore) {
        guard let last = store.items.map { $0.lastUsedAt ?? $0.createdAt }.max() else { return }
        let deadline = Date().addingTimeInterval(2)
        while Date() <= last, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.001) // sub-allow: poll interval while waiting for the clock-tick condition, not a fixed wait
        }
    }

    @MainActor
    private func addText(_ store: ClipboardHistoryStore, _ text: String) {
        waitForDistinctTimestamp(in: store)
        store.add(.text(text))
    }

    @MainActor
    private func addOCRText(_ store: ClipboardHistoryStore, _ text: String) {
        waitForDistinctTimestamp(in: store)
        store.addOCRText(text)
    }

    private func ghostItem(text: String) -> ClipboardHistoryItem {
        ClipboardHistoryItem(
            kind: .text,
            preview: text,
            text: text,
            contentHash: "text:clipboard:\(text)"
        )
    }

    // MARK: - Add & ordering

    @MainActor
    @Test("Thêm text thì đứng đầu danh sách (mới nhất trước)")
    func addTextNewestFirst() {
        let (store, directory) = makeStore()
        defer { removeDirectory(directory) }

        addText(store, "first")
        addText(store, "second")
        addText(store, "third")

        #expect(store.items.map(\.text) == ["third", "second", "first"])
        #expect(store.items.allSatisfy { $0.kind == .text && $0.origin == .clipboard && !$0.isPinned })
    }

    @MainActor
    @Test("Text rỗng bị từ chối, cả clipboard lẫn OCR")
    func emptyTextIsRejected() {
        let (store, directory) = makeStore()
        defer { removeDirectory(directory) }

        store.add(.text(""))
        store.addOCRText("")

        #expect(store.items.isEmpty)
    }

    @MainActor
    @Test("Vượt limit thì item cũ chưa pin bị loại, item đã pin được giữ")
    func limitDropsOldestUnpinnedOnly() {
        let (store, directory) = makeStore(limit: 2)
        defer { removeDirectory(directory) }

        addText(store, "pinned")
        store.togglePin(store.items[0])
        addText(store, "old")
        addText(store, "newer")
        addText(store, "newest")

        #expect(store.items.count == 3)
        #expect(store.items.contains { $0.text == "pinned" && $0.isPinned })
        #expect(!store.items.contains { $0.text == "old" })
        #expect(store.items.contains { $0.text == "newer" })
        #expect(store.items.contains { $0.text == "newest" })
    }

    // MARK: - Duplicate handling

    @MainActor
    @Test("Thêm lại text trùng thì không tạo item mới mà bump item cũ lên đầu")
    func duplicateTextBumpsExistingItem() throws {
        let (store, directory) = makeStore()
        defer { removeDirectory(directory) }

        addText(store, "alpha")
        addText(store, "beta")
        let alphaID = try #require(store.items.first { $0.text == "alpha" }).id

        addText(store, "alpha")

        #expect(store.items.count == 2)
        #expect(store.items.first?.text == "alpha")
        #expect(store.items.first?.id == alphaID)
        #expect(store.items.first?.lastUsedAt != nil)
    }

    @MainActor
    @Test("Cùng một nội dung nhưng khác origin (clipboard vs OCR) là hai item riêng")
    func sameTextDifferentOriginIsNotDuplicate() {
        let (store, directory) = makeStore()
        defer { removeDirectory(directory) }

        addText(store, "same")
        addOCRText(store, "same")

        #expect(store.items.count == 2)
        #expect(store.items.contains { $0.origin == .clipboard && !$0.isOCRText })
        #expect(store.items.contains { $0.origin == .ocr && $0.isOCRText })
    }

    // MARK: - Pin / unpin

    @MainActor
    @Test("Pin đưa item lên đầu dù cũ hơn; unpin trả về thứ tự theo thời gian")
    func togglePinReordersAndUnpinRestoresOrder() throws {
        let (store, directory) = makeStore()
        defer { removeDirectory(directory) }

        addText(store, "oldest")
        addText(store, "middle")
        addText(store, "newest")
        let oldest = try #require(store.items.first { $0.text == "oldest" })

        store.togglePin(oldest)
        #expect(store.items.first?.text == "oldest")
        #expect(store.items.first?.isPinned == true)
        #expect(store.items.dropFirst().allSatisfy { !$0.isPinned })

        try store.togglePin(#require(store.items.first { $0.text == "oldest" }))
        #expect(store.items.map(\.text) == ["newest", "middle", "oldest"])
        #expect(store.items.allSatisfy { !$0.isPinned })
    }

    @MainActor
    @Test("Toggle pin item không tồn tại (id lạ) là no-op")
    func togglePinUnknownItemIsNoOp() {
        let (store, directory) = makeStore()
        defer { removeDirectory(directory) }

        addText(store, "kept")

        store.togglePin(ghostItem(text: "ghost"))

        #expect(store.items.map(\.text) == ["kept"])
        #expect(store.items.allSatisfy { !$0.isPinned })
    }

    // MARK: - Remove

    @MainActor
    @Test("Delete chỉ xoá đúng item được chọn")
    func deleteRemovesOnlyTarget() throws {
        let (store, directory) = makeStore()
        defer { removeDirectory(directory) }

        addText(store, "one")
        addText(store, "two")
        addText(store, "three")
        let middle = try #require(store.items.first { $0.text == "two" })

        store.delete(middle)

        #expect(store.items.map(\.text) == ["three", "one"])
    }

    @MainActor
    @Test("Delete item không tồn tại là no-op")
    func deleteUnknownItemIsNoOp() {
        let (store, directory) = makeStore()
        defer { removeDirectory(directory) }

        addText(store, "kept")
        store.delete(ghostItem(text: "ghost"))

        #expect(store.items.map(\.text) == ["kept"])
    }

    // MARK: - Clear all unpinned / undo

    @MainActor
    @Test("Clear unpinned giữ lại item đã pin, cho phép undo; undo khôi phục đúng thứ tự")
    func clearUnpinnedKeepsPinnedAndUndoRestores() {
        let (store, directory) = makeStore()
        defer { removeDirectory(directory) }

        addText(store, "pinned-old")
        store.togglePin(store.items[0])
        addText(store, "unpinned-mid")
        addText(store, "unpinned-new")

        store.clearUnpinned()

        #expect(store.items.map(\.text) == ["pinned-old"])
        #expect(store.canUndoClear)

        store.undoClear()

        #expect(!store.canUndoClear)
        #expect(store.items.first?.text == "pinned-old")
        #expect(store.items.dropFirst().map(\.text) == ["unpinned-new", "unpinned-mid"])
    }

    @MainActor
    @Test("Clear khi mọi item đều đã pin là no-op và không bật undo")
    func clearUnpinnedWithOnlyPinnedIsNoOp() {
        let (store, directory) = makeStore()
        defer { removeDirectory(directory) }

        addText(store, "only-pinned")
        store.togglePin(store.items[0])

        store.clearUnpinned()

        #expect(store.items.map(\.text) == ["only-pinned"])
        #expect(store.items.first?.isPinned == true)
        #expect(!store.canUndoClear)
    }

    // MARK: - Persistence

    @MainActor
    @Test("Persistence round-trip: store mới cùng thư mục nạp lại đúng item, thứ tự, pin, origin và id")
    func persistenceRoundTrip() throws {
        let (store, directory) = makeStore()
        defer { removeDirectory(directory) }

        addText(store, "persist-clipboard")
        addOCRText(store, "persist-ocr")
        addText(store, "persist-pinned")
        let pinned = try #require(store.items.first { $0.text == "persist-pinned" })
        store.togglePin(pinned)
        let expectedIDs = store.items.map(\.id)
        let expectedTexts = store.items.map(\.text)
        store.waitForWriteToComplete()

        let reloaded = ClipboardHistoryStore(limit: 100, storageDirectory: directory)

        #expect(reloaded.items.map(\.text) == expectedTexts)
        #expect(reloaded.items.map(\.id) == expectedIDs)
        #expect(reloaded.items.first?.text == "persist-pinned")
        #expect(reloaded.items.first?.isPinned == true)
        #expect(reloaded.items.contains { $0.text == "persist-ocr" && $0.origin == .ocr })
        #expect(reloaded.items.contains { $0.text == "persist-clipboard" && $0.origin == .clipboard })
    }

    @MainActor
    @Test("Item đã xoá không xuất hiện lại sau khi nạp lại từ đĩa")
    func deletedItemDoesNotResurrectAfterReload() throws {
        let (store, directory) = makeStore()
        defer { removeDirectory(directory) }

        addText(store, "stays")
        addText(store, "goes")
        let gone = try #require(store.items.first { $0.text == "goes" })
        store.delete(gone)
        store.waitForWriteToComplete()

        let reloaded = ClipboardHistoryStore(limit: 100, storageDirectory: directory)

        #expect(reloaded.items.map(\.text) == ["stays"])
    }
}
