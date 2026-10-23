@testable import TapMouseCore
import XCTest

final class TapMouseFileLogTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TapMouseFileLogTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testAppendsLinesInOrder() {
        let log = makeLog()
        log.write("first")
        log.write("second")
        log.flush()

        let lines = contents("tapmouse.log")?.split(separator: "\n") ?? []
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines.first?.hasSuffix("[TapMouse] first") == true)
        XCTAssertTrue(lines.last?.hasSuffix("[TapMouse] second") == true)
    }

    func testAppendsToExistingFileAcrossInstances() {
        let first = makeLog()
        first.write("old session")
        first.flush()

        let second = makeLog()
        second.write("new session")
        second.flush()

        let text = contents("tapmouse.log") ?? ""
        XCTAssertTrue(text.contains("old session"))
        XCTAssertTrue(text.contains("new session"))
    }

    func testKeepsRotatingAfterAllBackupsExist() {
        // Mỗi dòng dài hơn giới hạn 40 byte nên lần ghi nào cũng xoay vòng; 8 lần > 3 backup.
        let log = makeLog(maxFileSize: 40, maxBackupCount: 3)
        for index in 1 ... 8 {
            log.write("line \(index)")
        }
        log.flush()

        XCTAssertTrue(contents("tapmouse.log.1")?.contains("line 8") == true)
        XCTAssertTrue(contents("tapmouse.log.2")?.contains("line 7") == true)
        XCTAssertTrue(contents("tapmouse.log.3")?.contains("line 6") == true)
        XCTAssertNil(contents("tapmouse.log.4"))
    }

    func testReopensFileDeletedFromOutside() throws {
        let log = makeLog(pathCheckInterval: 0)
        log.write("before")
        log.flush()
        try FileManager.default.removeItem(at: directory.appendingPathComponent("tapmouse.log"))

        log.write("after")
        log.flush()

        XCTAssertTrue(contents("tapmouse.log")?.contains("after") == true)
    }

    private func makeLog(
        maxFileSize: UInt64 = 1_000_000,
        maxBackupCount: Int = 3,
        pathCheckInterval: TimeInterval = 10
    ) -> TapMouseFileLog {
        TapMouseFileLog(
            fileURL: directory.appendingPathComponent("tapmouse.log"),
            maxFileSize: maxFileSize,
            maxBackupCount: maxBackupCount,
            pathCheckInterval: pathCheckInterval
        )
    }

    private func contents(_ name: String) -> String? {
        try? String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
    }
}
