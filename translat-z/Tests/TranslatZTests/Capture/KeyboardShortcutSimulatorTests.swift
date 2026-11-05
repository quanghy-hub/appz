import ApplicationServices
@testable import TranslatZ
import XCTest

final class KeyboardShortcutSimulatorTests: XCTestCase {
    func testQwertyLayoutResolvesCAndV() {
        let qwertyTable: [CGKeyCode: Character] = [
            0: "a",
            1: "s",
            2: "d",
            8: "c",
            9: "v",
            11: "b"
        ]

        let cCode = KeyboardShortcutSimulator.resolveKeyCode(for: "c", fallback: 8) { qwertyTable[$0] }
        let vCode = KeyboardShortcutSimulator.resolveKeyCode(for: "v", fallback: 9) { qwertyTable[$0] }

        XCTAssertEqual(cCode, 8)
        XCTAssertEqual(vCode, 9)
    }

    func testDvorakLayoutResolvesCAndV() {
        let dvorakTable: [CGKeyCode: Character] = [
            8: "i",
            9: "p",
            34: "c",
            47: "v"
        ]

        let cCode = KeyboardShortcutSimulator.resolveKeyCode(for: "c", fallback: 8) { dvorakTable[$0] }
        let vCode = KeyboardShortcutSimulator.resolveKeyCode(for: "v", fallback: 9) { dvorakTable[$0] }

        XCTAssertEqual(cCode, 34)
        XCTAssertEqual(vCode, 47)
    }

    func testUnknownLayoutFallsBackToDefaultCodes() {
        let emptyTable: [CGKeyCode: Character] = [:]

        let cCode = KeyboardShortcutSimulator.resolveKeyCode(for: "c", fallback: 8) { emptyTable[$0] }
        let vCode = KeyboardShortcutSimulator.resolveKeyCode(for: "v", fallback: 9) { emptyTable[$0] }

        XCTAssertEqual(cCode, 8)
        XCTAssertEqual(vCode, 9)
    }

    func testCopyKeyCodeAndPasteKeyCodeHelpers() {
        let customTable: [CGKeyCode: Character] = [
            50: "C",
            51: "V"
        ]

        let cCode = KeyboardShortcutSimulator.copyKeyCode { customTable[$0] }
        let vCode = KeyboardShortcutSimulator.pasteKeyCode { customTable[$0] }

        XCTAssertEqual(cCode, 50)
        XCTAssertEqual(vCode, 51)
    }

    func testCurrentLayoutCharacterDoesNotCrash() {
        // In the macOS test environment, ANSI key 8 typically maps to 'c'
        let char = KeyboardShortcutSimulator.currentLayoutCharacter(for: 8)
        if let char {
            XCTAssertEqual(char.lowercased(), "c")
        }
    }

    func testSimulationEndpointsDoNotCrash() {
        var postedTap: CGEventTapLocation?
        var postedEvents: [CGEvent] = []

        let interceptor: (CGEvent, CGEventTapLocation) -> Void = { event, tap in
            postedEvents.append(event)
            postedTap = tap
        }

        KeyboardShortcutSimulator.copy(post: interceptor)
        XCTAssertEqual(postedEvents.count, 2)
        XCTAssertEqual(postedTap, .cgSessionEventTap)
        postedEvents.removeAll()

        KeyboardShortcutSimulator.paste(post: interceptor)
        XCTAssertEqual(postedEvents.count, 2)
        XCTAssertEqual(postedTap, .cgSessionEventTap)
        postedEvents.removeAll()

        KeyboardShortcutSimulator.movePaste(post: interceptor)
        XCTAssertEqual(postedEvents.count, 2)
        XCTAssertEqual(postedTap, .cgSessionEventTap)
    }
}
