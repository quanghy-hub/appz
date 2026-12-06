import AppzHotKey
import Foundation

public enum WindowArrangement: String, Sendable {
    case leftHalf
    case rightHalf
    case topHalf
    case bottomHalf
    case maximize
    case center
    case resizeLarger
    case resizeSmaller
}

public protocol ActionContext: AnyObject {
    func log(_ message: String)
    func runShortcut(_ shortcut: AppzShortcut)
    func clickFrontmostWindowButton(_ attribute: String) -> Bool
    func arrangeFrontWindow(_ arrangement: WindowArrangement)
    func postHorizontalScroll(direction: Int32, label: String)
    func postMediaKey(_ key: Int32)
    func runAppleScript(_ script: String, label: String)
    func runAppleScriptSystemKeystroke(keyCode: Int, modifiers: [String], label: String)
    func openSystemApplication(path: String, label: String)
    func openURL(_ string: String)
    func openApp(bundleIdentifier: String)
    func runShellCommand(_ command: String)
}
