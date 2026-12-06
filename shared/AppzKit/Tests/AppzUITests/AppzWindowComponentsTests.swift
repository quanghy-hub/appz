import AppKit
@testable import AppzUI
import SwiftUI
import Testing

@Suite("AppzStatusItem & AppzSettingsWindowController")
struct AppzWindowComponentsTests {
    // MARK: - AppzStatusItem

    @Test @MainActor
    func statusItemConfiguresButtonAndMenu() {
        let status = AppzStatusItem()
        defer { NSStatusBar.system.removeStatusItem(status.item) }
        #expect(status.item.length == NSStatusItem.squareLength)
        #expect(status.button?.imagePosition == .imageOnly)

        status.setSymbol("mic.fill", accessibilityDescription: "Mic")
        #expect(status.button?.image != nil)
        #expect(status.button?.image?.isTemplate == true)

        status.setToolTip("Đang nghe")
        #expect(status.button?.toolTip == "Đang nghe")

        status.setAppearsDisabled(true)
        #expect(status.button?.appearsDisabled == true)

        let menu = NSMenu()
        status.setMenu(menu)
        #expect(status.item.menu === menu)
    }

    @Test @MainActor
    func statusItemSupportsVariableLength() {
        let status = AppzStatusItem(length: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(status.item) }
        #expect(status.item.length == NSStatusItem.variableLength)
    }

    // MARK: - AppzSettingsWindowController

    @Test @MainActor
    func settingsWindowUsesFixedContentSize() {
        let size = NSSize(width: 320, height: 240)
        let controller = AppzSettingsWindowController(title: "Test", sizing: .fixed(size)) {
            Text("Nội dung")
        }
        #expect(controller.window?.title == "Test")
        #expect(controller.window?.contentView?.frame.size == size)
        #expect(controller.window?.styleMask.contains(.titled) == true)
        #expect(controller.window?.delegate === controller)
        #expect(controller.window?.isReleasedWhenClosed == false)
    }

    @Test @MainActor
    func settingsWindowAppliesMinimumSize() {
        let controller = AppzSettingsWindowController(
            title: "Test",
            sizing: .fixed(NSSize(width: 320, height: 240)),
            styleMask: [.titled, .resizable],
            minSize: NSSize(width: 300, height: 200)
        ) {
            Text("Nội dung")
        }
        #expect(controller.window?.minSize == NSSize(width: 300, height: 200))
    }

    @Test @MainActor
    func settingsWindowCallsOnCloseWhenClosed() {
        let controller = AppzSettingsWindowController(
            title: "Test",
            sizing: .fixed(NSSize(width: 200, height: 100))
        ) {
            Text("Nội dung")
        }
        var closed = false
        controller.onClose = { closed = true }
        controller.window?.close()
        #expect(closed)
    }

    @Test
    func windowReachabilityRequiresVisibleOverlap() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        #expect(AppzSettingsWindowController.isWindowReachable(
            frame: CGRect(x: 100, y: 100, width: 400, height: 300),
            visibleFrames: [screen]
        ))
        #expect(!AppzSettingsWindowController.isWindowReachable(
            frame: CGRect(x: 2000, y: 0, width: 400, height: 300),
            visibleFrames: [screen]
        ))
        // Chồng 5×10 = 50 điểm² < ngưỡng 100.
        #expect(!AppzSettingsWindowController.isWindowReachable(
            frame: CGRect(x: 995, y: 0, width: 100, height: 10),
            visibleFrames: [screen]
        ))
        // Chồng đúng 10×10 = 100 điểm².
        #expect(AppzSettingsWindowController.isWindowReachable(
            frame: CGRect(x: 990, y: 0, width: 100, height: 10),
            visibleFrames: [screen]
        ))
    }
}
