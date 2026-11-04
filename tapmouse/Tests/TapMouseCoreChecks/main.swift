import Foundation
import TapMouseCore

try runHoldComboChecks()
runEngineChecks()
try runButtonActionChecks()
try runConfigChecks()
try runTrackpadChecks()

print("TapMouseCoreChecks passed")
