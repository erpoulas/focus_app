import Foundation
import Testing
@testable import BlockerCore

@Suite("Config writing")
struct ConfigWritingTests {
    @Test func roundTripsEverything() throws {
        var c = Config()
        c.sites = ["reddit.com", "*.tumblr.com", "youtube.com/shorts"]
        c.allow = ["reddit.com/r/swift"]
        c.apps = ["com.valvesoftware.steam"]
        c.minutes = 45
        c.schedule = try Schedule(days: [.monday, .friday], start: 23 * 60, end: 7 * 60)
        c.limits = [TimeLimit(sites: ["instagram.com"], perHour: 5, perDay: 20), TimeLimit(sites: ["x.com"], perDay: 10)]
        let parsed = try Config.parse(c.jsonData())
        #expect(parsed == c)
    }

    @Test func roundTripsEmpty() throws {
        #expect(try Config.parse(Config().jsonData()) == Config())
    }

    @Test func isReadableJSON() throws {
        var c = Config()
        c.sites = ["reddit.com"]
        c.schedule = try Schedule(days: [.monday], start: 9 * 60, end: 17 * 60)
        let text = String(decoding: c.jsonData(), as: UTF8.self)
        #expect(text.contains(#""start" : "09:00""#))
        #expect(text.contains(#""days" : ["#))
        #expect(text.contains("\n"))
    }

    @Test func daysWrittenInWeekOrder() throws {
        var c = Config()
        c.schedule = try Schedule(days: [.sunday, .monday, .saturday], start: 60, end: 120)
        let text = String(decoding: c.jsonData(), as: UTF8.self)
        let mon = text.range(of: "\"mon\"")!.lowerBound, sat = text.range(of: "\"sat\"")!.lowerBound, sun = text.range(of: "\"sun\"")!.lowerBound
        #expect(mon < sat && sat < sun)
    }
}

@Suite("Schedule from components")
struct ScheduleComponentsTests {
    @Test func buildsFromMinutes() throws {
        let s = try Schedule(days: [.tuesday], start: 9 * 60 + 30, end: 17 * 60)
        #expect(s.start == 570 && s.end == 1020 && s.days == [.tuesday])
    }

    @Test func rejectsSameStartAndEnd() {
        #expect(throws: ScheduleError.emptyWindow) { try Schedule(days: [.monday], start: 60, end: 60) }
    }

    @Test func rejectsNoDays() {
        #expect(throws: ScheduleError.noDays) { try Schedule(days: [], start: 60, end: 120) }
    }
}

@Suite("Site entry tidying")
struct SiteTidyTests {
    @Test(arguments: [
        ("reddit.com", "reddit.com"),
        ("  Reddit.com  ", "reddit.com"),
        ("https://www.reddit.com/r/videos/", "reddit.com/r/videos"),
        ("http://reddit.com/", "reddit.com"),
        ("*.tumblr.com", "*.tumblr.com"),
        ("youtube.com/shorts?x=1", "youtube.com/shorts"),
        ("www.instagram.com/direct/inbox/", "instagram.com/direct/inbox"),
    ])
    func tidies(_ pair: (String, String)) {
        #expect(SiteRule.tidy(pair.0) == pair.1)
    }

    @Test(arguments: ["", "red*it.com", "a b.com", "*"])
    func rejectsInvalid(_ text: String) {
        #expect(SiteRule.tidy(text) == nil)
    }

    @Test func tidiedEntryMatchesTheSameThings() {
        let raw = "https://www.reddit.com/r/videos/"
        let tidy = SiteRule.tidy(raw)!
        for url in ["https://reddit.com/r/videos/x", "https://old.reddit.com/r/videos", "https://reddit.com/r/swift"] {
            #expect(RuleMatcher.isBlocked(url, sites: [raw], allow: []) == RuleMatcher.isBlocked(url, sites: [tidy], allow: []))
        }
    }
}
