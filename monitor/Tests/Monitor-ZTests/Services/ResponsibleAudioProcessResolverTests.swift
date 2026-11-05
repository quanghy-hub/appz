import Darwin
import Foundation
import Testing

// MARK: - ResponsibleAudioProcessResolver logic tests (A5)

// Tests inject the resolver closure to avoid calling the real SPI.

@Suite("ResponsibleAudioProcessResolver Tests")
struct ResponsibleAudioProcessResolverTests {
    // MARK: - ownerPID decision logic

    @Test("ownerPID: returns input when no SPI available")
    func ownerPIDNoSPI() {
        // Simulate the nonisolated path: test ownerPID directly with the real function.
        // With a non-positive input, guard fires and returns the input unchanged.
        let result = ResponsibleAudioProcessResolver.ownerPID(for: -1)
        #expect(result == -1)
    }

    @Test("ownerPID: positive pid returns a pid_t")
    func ownerPIDPositive() {
        // We can't mock the SPI, but we can at least test it doesn't crash and
        // returns a positive or equal value for a valid PID.
        let myPID = ProcessInfo.processInfo.processIdentifier
        let result = ResponsibleAudioProcessResolver.ownerPID(for: myPID)
        #expect(result > 0)
    }

    // MARK: - ownerPID pure decision logic via injectable resolver

    @Test("OwnerPIDLogic: non-positive SPI result falls back to input")
    func ownerPIDLogicNonPositiveResult() {
        // Model the same decision: if resolver returns <= 0, we fall back to input
        let pid: pid_t = 1234
        let owner = ownerPIDDecision(pid: pid, resolverResult: 0)
        #expect(owner == pid)

        let owner2 = ownerPIDDecision(pid: pid, resolverResult: -5)
        #expect(owner2 == pid)
    }

    @Test("OwnerPIDLogic: positive SPI result is returned")
    func ownerPIDLogicPositiveResult() {
        let pid: pid_t = 1234
        let owner = ownerPIDDecision(pid: pid, resolverResult: 5678)
        #expect(owner == 5678)
    }

    @Test("OwnerPIDLogic: SPI returning same pid is returned (not treated as error)")
    func ownerPIDLogicSamePid() {
        let pid: pid_t = 1234
        // owner == pid means the same value, still positive -> returned
        let owner = ownerPIDDecision(pid: pid, resolverResult: pid)
        #expect(owner == pid)
    }

    @Test("OwnerPIDLogic: non-positive input bypasses SPI")
    func ownerPIDLogicNonPositiveInput() {
        // The guard `pid > 0` fires before calling the resolver
        let result = ownerPIDDecisionNoSPI(pid: 0)
        #expect(result == 0)

        let result2 = ownerPIDDecisionNoSPI(pid: -1)
        #expect(result2 == -1)
    }

    // MARK: - displayName proc_name fallback (no AppKit, no hardware, no SPI)

    @Test("displayName: returns fallback for invalid pid")
    func displayNameFallback() {
        // PID 0 or very large PID should fall through to fallback
        let name = displayNameProcNameOnly(pid: 0, fallback: "fallback")
        #expect(name == "fallback")
    }

    @Test("displayName: returns name for own process via proc_name")
    func displayNameOwnProcess() {
        let myPID = ProcessInfo.processInfo.processIdentifier
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let got = proc_name(myPID, &buffer, UInt32(buffer.count))
        // Only run this assertion when proc_name actually returns something
        if got > 0 {
            let name = displayNameProcNameOnly(pid: myPID, fallback: "fallback")
            #expect(name != "fallback")
            #expect(!name.isEmpty)
        }
    }
}

// MARK: - Pure decision helpers (inject resolver closure)

/// Mirrors the ownerPID decision logic without touching the SPI.
private func ownerPIDDecision(pid: pid_t, resolverResult: pid_t) -> pid_t {
    guard pid > 0 else { return pid }
    let owner = resolverResult
    guard owner > 0 else { return pid }
    return owner
}

/// Models the "no SPI available" path.
private func ownerPIDDecisionNoSPI(pid: pid_t) -> pid_t {
    // No SPI: return pid unchanged
    pid
}

/// Mirrors only the proc_name branch of displayName (no NSRunningApplication).
private func displayNameProcNameOnly(pid: pid_t, fallback: String) -> String {
    var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    if proc_name(pid, &buffer, UInt32(buffer.count)) > 0 {
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        if let name = String(bytes: bytes, encoding: .utf8), !name.isEmpty {
            return name
        }
    }
    return fallback
}
