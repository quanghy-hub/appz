import Foundation

// MARK: - Shared test actor helpers used across SearchViewModelTests

/// A simple counter actor used in concurrent test scenarios.
actor ScanCounter {
    var value = 0
    func inc() {
        value += 1
    }
}
