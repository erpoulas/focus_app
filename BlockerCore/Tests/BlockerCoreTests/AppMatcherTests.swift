import Testing
@testable import BlockerCore

@Suite("App matcher")
struct AppMatcherTests {
    let apps = ["com.valvesoftware.steam", "com.hnc.Discord"]

    @Test func matchesListedBundleID() {
        #expect(AppMatcher.shouldBlock("com.valvesoftware.steam", apps: apps))
    }

    @Test func bundleIDsAreCaseInsensitive() {
        #expect(AppMatcher.shouldBlock("com.hnc.discord", apps: apps))
        #expect(AppMatcher.shouldBlock("COM.VALVESOFTWARE.STEAM", apps: apps))
    }

    @Test func noPrefixOrSubstringMatching() {
        #expect(!AppMatcher.shouldBlock("com.valvesoftware.steam.helper", apps: apps))
        #expect(!AppMatcher.shouldBlock("com.valvesoftware", apps: apps))
    }

    @Test func ignoresUnlistedAndMissing() {
        #expect(!AppMatcher.shouldBlock("com.apple.TextEdit", apps: apps))
        #expect(!AppMatcher.shouldBlock(nil, apps: apps))
        #expect(!AppMatcher.shouldBlock("", apps: [""]))
    }

    @Test(arguments: ["com.apple.finder", "com.apple.dock", "com.apple.loginwindow",
                      "com.apple.systemuiserver", "com.apple.controlcenter", "local.blocker"])
    func neverBlocksProtected(_ id: String) {
        #expect(!AppMatcher.shouldBlock(id, apps: [id]))
        #expect(!AppMatcher.shouldBlock(id.uppercased(), apps: [id]))
    }

    @Test func protectedEntriesAreReported() {
        #expect(AppMatcher.protectedEntries(in: ["com.apple.Finder", "com.valvesoftware.steam"]) == ["com.apple.Finder"])
    }
}
