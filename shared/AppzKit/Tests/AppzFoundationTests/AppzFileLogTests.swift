@testable import AppzFoundation
import Foundation
import Testing

@Suite("AppzFileLog")
struct AppzFileLogTests {
    private func makeDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("AppzFileLogTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func contents(_ name: String, in directory: URL) -> String? {
        try? String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
    }

    @Test
    func appendsAndRotatesKeepingNewestBackups() {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = AppzFileLog(configuration: .init(
            fileURL: directory.appendingPathComponent("app.log"),
            maxFileSize: 20,
            maxBackupCount: 3,
            pathCheckInterval: 0,
            tag: "Test",
            queueLabel: "test.file-log"
        ))
        for index in 1 ... 8 {
            log.write("line \(index)")
        }
        log.flushSync()

        #expect(contents("app.log.1", in: directory)?.contains("line 8") == true)
        #expect(contents("app.log.2", in: directory)?.contains("line 7") == true)
        #expect(contents("app.log.3", in: directory)?.contains("line 6") == true)
        #expect(contents("app.log.4", in: directory) == nil)
    }

    @Test
    func reopensFileDeletedFromOutside() throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = AppzFileLog(configuration: .init(
            fileURL: directory.appendingPathComponent("app.log"),
            pathCheckInterval: 0,
            queueLabel: "test.file-log"
        ))
        log.write("before")
        log.flushSync()
        try FileManager.default.removeItem(at: directory.appendingPathComponent("app.log"))

        log.write("after")
        log.flushSync()

        #expect(contents("app.log", in: directory)?.contains("after") == true)
    }

    @Test
    func appliesConfiguredFilePermissions() throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = AppzFileLog(configuration: .init(
            fileURL: directory.appendingPathComponent("app.log"),
            filePermissions: 0o600,
            queueLabel: "test.file-log"
        ))
        log.write("secret-ish")
        log.flushSync()

        let attributes = try FileManager.default.attributesOfItem(
            atPath: directory.appendingPathComponent("app.log").path
        )
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }
}
