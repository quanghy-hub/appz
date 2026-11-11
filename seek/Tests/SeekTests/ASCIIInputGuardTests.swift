@testable import Seek
import Testing

@MainActor
struct ASCIIInputGuardTests {
    // MARK: - Helpers

    /// Builds a fake backend. `current` starts at `initialCurrent`; `select`
    /// updates it and appends the ID to `calls`.
    private static func makeBackend(
        initialCurrent: String,
        asciiID: String = "com.apple.keylayout.ABC"
    ) -> (backend: ASCIIInputGuard.Backend, calls: Box<[String]>) {
        let calls = Box<[String]>([])
        let currentBox = Box(initialCurrent)

        let backend = ASCIIInputGuard.Backend(
            currentID: { currentBox.value },
            asciiID: { asciiID },
            select: { id in
                calls.value.append(id)
                currentBox.value = id
            }
        )
        return (backend, calls)
    }

    // MARK: - Tests

    @Test func engageFromTelex_selectsABC_thenReleaseRestoresTelex() {
        let telex = "com.viettelex.inputmethod.telex.vi"
        let abc = "com.apple.keylayout.ABC"

        let (backend, calls) = Self.makeBackend(initialCurrent: telex, asciiID: abc)
        let sut = ASCIIInputGuard(backend: backend)

        sut.engage()
        #expect(calls.value == [abc])

        sut.release()
        #expect(calls.value == [abc, telex])
    }

    @Test func engageWhenAlreadyABC_selectsNothing_andReleaseSelectsNothing() {
        let abc = "com.apple.keylayout.ABC"

        let (backend, calls) = Self.makeBackend(initialCurrent: abc, asciiID: abc)
        let sut = ASCIIInputGuard(backend: backend)

        sut.engage()
        #expect(calls.value.isEmpty)

        sut.release()
        #expect(calls.value.isEmpty)
    }

    @Test func doubleEngage_thenRelease_restoresTelexNotABC() {
        let telex = "com.viettelex.inputmethod.telex.vi"
        let abc = "com.apple.keylayout.ABC"

        let (backend, calls) = Self.makeBackend(initialCurrent: telex, asciiID: abc)
        let sut = ASCIIInputGuard(backend: backend)

        sut.engage() // saves telex, selects ABC; current is now ABC
        sut.engage() // current == ascii, so no-op — must not overwrite savedID with ABC
        sut.release() // must restore telex, not ABC

        // first engage selects ABC; second engage is a no-op (already on ABC);
        // release restores telex
        #expect(calls.value == [abc, telex])
    }

    @Test func doubleRelease_restoresOnce() {
        let telex = "com.viettelex.inputmethod.telex.vi"
        let abc = "com.apple.keylayout.ABC"

        let (backend, calls) = Self.makeBackend(initialCurrent: telex, asciiID: abc)
        let sut = ASCIIInputGuard(backend: backend)

        sut.engage()
        sut.release()
        sut.release() // second release is a no-op

        #expect(calls.value == [abc, telex])
    }

    @Test func verifyReassertsAfterRevert() {
        let telex = "com.viettelex.inputmethod.telex.vi"
        let abc = "com.apple.keylayout.ABC"

        let calls = Box<[String]>([])
        let currentBox = Box(telex)
        let backend = ASCIIInputGuard.Backend(
            currentID: { currentBox.value },
            asciiID: { abc },
            select: { id in
                calls.value.append(id)
                currentBox.value = id
            }
        )
        let sut = ASCIIInputGuard(backend: backend)

        sut.engage()
        #expect(calls.value == [abc])

        // Simulate input method reverting back to telex while engaged
        currentBox.value = telex
        sut.verifyEngaged()
        #expect(calls.value == [abc, abc])

        sut.release()
        #expect(calls.value == [abc, abc, telex])
    }
}

// MARK: - Utilities

/// Reference-type box so closures can capture and mutate a value.
private final class Box<T> {
    var value: T
    init(_ value: T) {
        self.value = value
    }
}
