import AppKit
@testable import AppzHotKey
import Testing

// MARK: - Spy port

/// Backend Carbon giả: ghi lại refcon/ID do manager đẩy xuống và cho phép mô phỏng một lần bấm hotkey
/// đúng theo đường đi thật (refcon -> manager sở hữu -> action).
@MainActor
final class SpyCarbonPort: CarbonHotKeyPort {
    var installSucceeds = true
    var registerSucceeds = true
    private(set) var installCount = 0
    private(set) var removeHandlerCount = 0
    private(set) var refcons: [UnsafeMutableRawPointer] = []
    private(set) var registeredIDs: [UInt32] = []
    private(set) var registeredSignatures: [OSType] = []
    private(set) var unregisterCount = 0

    var lastRefcon: UnsafeMutableRawPointer? {
        refcons.last
    }

    func installEventHandler(refcon: UnsafeMutableRawPointer) -> Bool {
        installCount += 1
        guard installSucceeds else { return false }
        refcons.append(refcon)
        return true
    }

    func registerHotKey(id: UInt32, signature: OSType, shortcut _: AppzShortcut) -> CarbonHotKeyToken? {
        guard registerSucceeds else { return nil }
        registeredIDs.append(id)
        registeredSignatures.append(signature)
        return CarbonHotKeyToken(ref: nil)
    }

    func unregisterHotKey(_: CarbonHotKeyToken) {
        unregisterCount += 1
    }

    func removeEventHandler() {
        removeHandlerCount += 1
    }

    /// Giả lập sự kiện `kEventHotKeyPressed` mà Carbon sẽ giao cho manager đã cài handler tại `refcon`.
    func simulatePress(refconIndex: Int, id: UInt32) {
        AppzGlobalHotKeyManager.handlePress(refcon: refcons[refconIndex], id: id)
    }
}

@Suite("AppzGlobalHotKeyManager")
struct AppzGlobalHotKeyManagerTests {
    private static let shortcut = AppzShortcut(
        modifiers: [.command, .shift],
        keyCode: 1,
        keyLabel: "s"
    )

    @Test @MainActor
    func registerInstallsHandlerOnceAndReturnsID() {
        let port = SpyCarbonPort()
        let manager = AppzGlobalHotKeyManager(port: port)

        let first = manager.register(shortcut: Self.shortcut) {}
        let second = manager.register(shortcut: Self.shortcut) {}

        #expect(first == 1)
        #expect(second == 2)
        #expect(port.installCount == 1)
        #expect(port.registeredIDs == [1, 2])
        // Cùng một manager: cùng signature.
        #expect(Set(port.registeredSignatures).count == 1)
        #expect(port.refcons.count == 1)
    }

    @Test @MainActor
    func installFailureIsNotMarkedInstalledAndRetried() {
        let port = SpyCarbonPort()
        port.installSucceeds = false
        let manager = AppzGlobalHotKeyManager(port: port)

        #expect(manager.register(shortcut: Self.shortcut) {} == nil)
        #expect(port.registeredIDs.isEmpty)
        #expect(port.installCount == 1)

        // OS từ chối lần đầu: lần sau phải thử cài lại thay vì coi như đã cài.
        port.installSucceeds = true
        #expect(manager.register(shortcut: Self.shortcut) {} == 1)
        #expect(port.installCount == 2)
    }

    @Test @MainActor
    func registerFailureReturnsNil() {
        let port = SpyCarbonPort()
        port.registerSucceeds = false
        let manager = AppzGlobalHotKeyManager(port: port)

        #expect(manager.register(shortcut: Self.shortcut) {} == nil)
    }

    @Test @MainActor
    func unregisterAllReleasesEveryHotKey() {
        let port = SpyCarbonPort()
        let manager = AppzGlobalHotKeyManager(port: port)
        manager.register(shortcut: Self.shortcut) {}
        manager.register(shortcut: Self.shortcut) {}

        manager.unregisterAll()
        #expect(port.unregisterCount == 2)
        // ID không còn tồn tại: bấm lại không được chạy action lần nữa.
        var fired = 0
        manager.register(shortcut: Self.shortcut) { fired += 1 }
        manager.unregisterAll()
        #expect(fired == 0)
    }

    /// Regression: callback Carbon từng dispatch cứng vào `AppzGlobalHotKeyManager.shared`,
    /// nên instance thứ hai tạo bằng init công khai không bao giờ chạy action của nó.
    @Test @MainActor
    func secondInstanceDispatchesItsOwnHotKey() async throws {
        let port = SpyCarbonPort()
        let first = AppzGlobalHotKeyManager(port: port)
        let second = AppzGlobalHotKeyManager(port: port)

        var firstFired = 0
        var secondFired = 0
        let firstID = try #require(first.register(shortcut: Self.shortcut) { firstFired += 1 })
        let secondID = try #require(second.register(shortcut: Self.shortcut) { secondFired += 1 })

        // Mỗi instance cài handler riêng với refcon riêng.
        #expect(port.refcons.count == 2)
        // Hai instance dùng signature khác nhau: (signature, id) không đụng nhau ở tầng Carbon.
        #expect(Set(port.registeredSignatures).count == 2)

        port.simulatePress(refconIndex: 1, id: secondID)
        try await Task.sleep(for: .milliseconds(50)) // sub-allow fixed sleep: let the Carbon callback reach the main queue
        #expect(secondFired == 1)
        #expect(firstFired == 0)

        port.simulatePress(refconIndex: 0, id: firstID)
        try await Task.sleep(for: .milliseconds(50)) // sub-allow fixed sleep: let the Carbon callback reach the main queue
        #expect(firstFired == 1)
        #expect(secondFired == 1)
    }
}
