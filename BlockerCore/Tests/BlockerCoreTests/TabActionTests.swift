import Testing
@testable import BlockerCore

@Suite("Shorts address")
struct ShortsRedirectTests {
    @Test(arguments: [
        "https://www.youtube.com/shorts/aB3_-xYz09Q",
        "https://youtube.com/shorts/aB3_-xYz09Q",
        "https://m.youtube.com/shorts/aB3_-xYz09Q",
        "http://www.youtube.com/shorts/aB3_-xYz09Q/",
        "https://www.youtube.com/shorts/aB3_-xYz09Q?feature=share&t=3#x",
        "HTTPS://WWW.YouTube.com/shorts/aB3_-xYz09Q",
    ])
    func becomesWatchKeepingTheCaseOfTheID(url: String) {
        #expect(ShortsRedirect.watchURL(for: url) == "https://www.youtube.com/watch?v=aB3_-xYz09Q")
    }

    @Test(arguments: [
        "https://www.youtube.com/shorts",
        "https://www.youtube.com/shorts/",
        "https://www.youtube.com/shorts/abc/extra",
        "https://www.youtube.com/shorts/abc%26list%3Dx",
        "https://www.youtube.com/watch?v=abc",
        "https://www.youtube.com/@MrBeast/shorts",
        "https://www.youtube.com/results?search_query=/shorts/abc",
        "https://notyoutube.com/shorts/abc",
        "https://youtube.com.evil.net/shorts/abc",
        "https://example.com/shorts/abc",
        "about:blank",
        "",
    ])
    func leavesEverythingElseAlone(url: String) {
        #expect(ShortsRedirect.watchURL(for: url) == nil)
    }
}

@Suite("Tab action")
struct TabActionTests {
    private let short = "https://www.youtube.com/shorts/abc"
    private func decide(_ url: String, sites: [String] = [], allow: [String] = [], shorts: Bool = true) -> TabAction {
        TabAction.decide(url: url, ruleSets: [RuleSet(sites: sites, allow: allow)], redirectShorts: shorts)
    }

    @Test func redirectsShortsWithNoRulesAtAll() {
        #expect(TabAction.decide(url: short, ruleSets: [], redirectShorts: true)
            == .open("https://www.youtube.com/watch?v=abc"))
    }

    @Test func redirectsShortsWhileOtherSitesAreBlocked() {
        #expect(decide(short, sites: ["reddit.com"]) == .open("https://www.youtube.com/watch?v=abc"))
    }

    @Test func blockOnYouTubeOrShortsWins() {
        #expect(decide(short, sites: ["youtube.com"]) == .blank)
        #expect(decide(short, sites: ["youtube.com/shorts"]) == .blank)
    }

    @Test func blockFromAnyRuleSetWins() {
        let sets = [RuleSet(sites: ["reddit.com"], allow: []), RuleSet(sites: ["youtube.com"], allow: [])]
        #expect(TabAction.decide(url: short, ruleSets: sets, redirectShorts: true) == .blank)
    }

    @Test func neverOpensABlockedPage() {
        #expect(decide(short, sites: ["youtube.com/watch"]) == .blank)
        #expect(decide(short, sites: ["youtube.com"], allow: ["youtube.com/shorts"]) == .blank)
    }

    @Test func canBeTurnedOffPerBrowser() {
        #expect(decide(short, shorts: false) == .leave)
        #expect(decide(short, sites: ["youtube.com"], shorts: false) == .blank)
    }

    @Test func leavesOtherPages() {
        #expect(decide("https://www.youtube.com/watch?v=abc") == .leave)
        #expect(decide("https://reddit.com/", sites: ["reddit.com"]) == .blank)
    }
}
