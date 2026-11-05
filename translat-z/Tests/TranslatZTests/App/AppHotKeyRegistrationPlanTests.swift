import AppzHotKey
@testable import TranslatZ
import XCTest

final class AppHotKeyRegistrationPlanTests: XCTestCase {
    @MainActor
    func testPlanEquality() {
        let settings = AppSettings()
        let recordingSettings = ScreenRecordingSettings()

        let plan1 = AppHotKeyRegistrationPlan.make(appSettings: settings, screenRecordingSettings: recordingSettings)
        let plan2 = AppHotKeyRegistrationPlan.make(appSettings: settings, screenRecordingSettings: recordingSettings)
        XCTAssertEqual(plan1, plan2)

        settings.enableClipboardHistory.toggle()
        let plan3 = AppHotKeyRegistrationPlan.make(appSettings: settings, screenRecordingSettings: recordingSettings)
        XCTAssertNotEqual(plan1, plan3)
    }
}
