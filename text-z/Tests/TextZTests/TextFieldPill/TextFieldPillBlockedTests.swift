import Testing

@Suite("Text-field pill blocklist")
@MainActor
struct TextFieldPillBlockedTests {
    @Test("listed bundle is blocked")
    func listedBundleIsBlocked() {
        #expect(TextFieldPillController.isBundleBlocked("com.apple.Passwords", blocked: ["com.apple.Passwords"]))
    }

    @Test("unlisted bundle is not blocked")
    func unlistedBundleIsNotBlocked() {
        #expect(!TextFieldPillController.isBundleBlocked("com.apple.Safari", blocked: ["com.apple.Passwords"]))
    }

    @Test("nil bundle is never blocked")
    func nilBundleIsNeverBlocked() {
        #expect(!TextFieldPillController.isBundleBlocked(nil, blocked: ["com.apple.Passwords"]))
    }

    @Test("empty blocklist blocks nothing")
    func emptyBlocklistBlocksNothing() {
        #expect(!TextFieldPillController.isBundleBlocked("com.apple.Passwords", blocked: []))
    }
}
