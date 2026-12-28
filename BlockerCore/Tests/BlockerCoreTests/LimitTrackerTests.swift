import Foundation
import Testing
@testable import BlockerCore

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Athens")!
    return c
}()

private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
}

private func limit(_ sites: [String], hour: Int? = nil, day: Int? = nil) -> TimeLimit {
    TimeLimit(sites: sites, perHour: hour, perDay: day)
}

private func config(_ limits: [TimeLimit], allow: [String] = []) -> Config {
    var c = Config()
    c.limits = limits
    c.allow = allow
    return c
}

private let insta = "https://www.instagram.com/"
private let dms = "https://www.instagram.com/direct/inbox/"

private extension LimitTracker {
    /// Simulates `seconds` one-second ticks starting at `start`, with `urls` open.
    mutating func use(_ urls: [String], seconds: Int, from start: Date, config: Config) {
        for i in 0..<seconds {
            let now = start.addingTimeInterval(TimeInterval(i))
            refresh(config: config, now: now, calendar: calendar)
            record(activeURLs: urls, now: now, calendar: calendar)
        }
    }
    func blocks(_ url: String) -> Bool { RuleSet(sites: blockedSites, allow: allow).isBlocked(url) }
}

@Suite("Time limits: counting")
struct LimitCountingTests {
    let c = config([limit(["instagram.com"], hour: 5, day: 20)], allow: ["instagram.com/direct"])

    @Test func countsSecondsOnLimitedSite() {
        var t = LimitTracker()
        t.use([insta], seconds: 90, from: at(28, 10), config: c)
        #expect(t.status.first?.hourUsed == 90)
        #expect(t.status.first?.dayUsed == 90)
        #expect(t.blockedSites.isEmpty)
    }

    @Test func allowedPagesDontCount() {
        var t = LimitTracker()
        t.use([dms], seconds: 600, from: at(28, 10), config: c)
        #expect(t.status.first?.dayUsed == 0)
    }

    @Test func otherSitesDontCount() {
        var t = LimitTracker()
        t.use(["https://example.com/"], seconds: 60, from: at(28, 10), config: c)
        #expect(t.status.first?.dayUsed == 0)
    }

    @Test func twoTabsOnSameLimitCountOnce() {
        var t = LimitTracker()
        t.use([insta, "https://instagram.com/reels/"], seconds: 60, from: at(28, 10), config: c)
        #expect(t.status.first?.dayUsed == 60)
    }

    @Test func hourlyLimitBlocksUntilNextClockHour() {
        var t = LimitTracker()
        t.use([insta], seconds: 300, from: at(28, 10, 50), config: c)
        #expect(t.blocks(insta))
        #expect(!t.blocks(dms))
        t.refresh(config: c, now: at(28, 10, 59, 59), calendar: calendar)
        #expect(t.blocks(insta))
        t.refresh(config: c, now: at(28, 11, 0), calendar: calendar)
        #expect(!t.blocks(insta))
        #expect(t.status.first?.hourUsed == 0)
        #expect(t.status.first?.dayUsed == 300)
    }

    @Test func dailyLimitBlocksUntilMidnight() {
        var t = LimitTracker()
        for hour in 10..<14 { t.use([insta], seconds: 300, from: at(28, hour), config: c) }
        #expect(t.status.first?.dayUsed == 1200)
        t.refresh(config: c, now: at(28, 23, 0), calendar: calendar)
        #expect(t.blocks(insta))
        #expect(t.status.first?.doneForToday == true)
        t.refresh(config: c, now: at(29, 0, 0), calendar: calendar)
        #expect(!t.blocks(insta))
        #expect(t.status.first?.dayUsed == 0)
    }

    @Test func onlyDailyLimit() {
        var t = LimitTracker()
        let c = config([limit(["youtube.com"], day: 1)])
        t.use(["https://youtube.com/"], seconds: 60, from: at(28, 10), config: c)
        #expect(t.blocks("https://youtube.com/watch"))
    }

    @Test func noCountingOnceBlocked() {
        var t = LimitTracker()
        t.use([insta], seconds: 400, from: at(28, 10), config: c)
        #expect(t.status.first?.hourUsed == 300)
    }
}

@Suite("Time limits: editing")
struct LimitEditingTests {
    let base = config([limit(["instagram.com"], hour: 5, day: 20)])

    @Test func newLimitAppliesImmediately() {
        var t = LimitTracker()
        t.refresh(config: base, now: at(28, 10), calendar: calendar)
        let added = config([limit(["instagram.com"], hour: 5, day: 20), limit(["youtube.com"], hour: 1)])
        t.use(["https://youtube.com/"], seconds: 60, from: at(28, 10, 1), config: added)
        #expect(t.blocks("https://youtube.com/"))
    }

    @Test func stricterLimitAppliesImmediately() {
        var t = LimitTracker()
        t.use([insta], seconds: 120, from: at(28, 10), config: base)
        t.refresh(config: config([limit(["instagram.com"], hour: 2, day: 20)]), now: at(28, 10, 5), calendar: calendar)
        #expect(t.blocks(insta))
    }

    @Test func looserLimitWaitsUntilTomorrow() {
        var t = LimitTracker()
        t.use([insta], seconds: 300, from: at(28, 10), config: base)
        let looser = config([limit(["instagram.com"], hour: 30, day: 120)])
        t.refresh(config: looser, now: at(28, 10, 6), calendar: calendar)
        #expect(t.blocks(insta))
        #expect(t.status.first?.perHour == 5)
        t.refresh(config: looser, now: at(29, 10), calendar: calendar)
        #expect(t.status.first?.perHour == 30)
    }

    @Test func removingLimitWaitsUntilTomorrow() {
        var t = LimitTracker()
        t.use([insta], seconds: 300, from: at(28, 10), config: base)
        t.refresh(config: config([]), now: at(28, 10, 6), calendar: calendar)
        #expect(t.blocks(insta))
        t.refresh(config: config([]), now: at(29, 0), calendar: calendar)
        #expect(t.status.isEmpty)
    }

    @Test func removingPerHourWaitsButKeepsPerDay() {
        var t = LimitTracker()
        t.refresh(config: base, now: at(28, 10), calendar: calendar)
        t.refresh(config: config([limit(["instagram.com"], day: 20)]), now: at(28, 10, 1), calendar: calendar)
        #expect(t.status.first?.perHour == 5)
        #expect(t.status.first?.perDay == 20)
    }

    @Test func addingAllowWaitsUntilTomorrow() {
        var t = LimitTracker()
        t.use([insta], seconds: 300, from: at(28, 10), config: base)
        let withAllow = config([limit(["instagram.com"], hour: 5, day: 20)], allow: ["instagram.com"])
        t.refresh(config: withAllow, now: at(28, 10, 6), calendar: calendar)
        #expect(t.blocks(insta))
        t.refresh(config: withAllow, now: at(29, 10), calendar: calendar)
        #expect(!t.blocks(insta))
    }

    @Test func removingAllowAppliesImmediately() {
        let withAllow = config([limit(["instagram.com"], hour: 5, day: 20)], allow: ["instagram.com/direct"])
        var t = LimitTracker()
        t.refresh(config: withAllow, now: at(28, 10), calendar: calendar)
        t.use([dms], seconds: 300, from: at(28, 10, 1), config: base)
        #expect(t.blocks(dms))
    }

    @Test func survivesSaveAndLoad() throws {
        var t = LimitTracker()
        t.use([insta], seconds: 300, from: at(28, 10), config: base)
        let data = try JSONEncoder().encode(t)
        var loaded = try JSONDecoder().decode(LimitTracker.self, from: data)
        #expect(loaded == t)
        loaded.refresh(config: base, now: at(28, 10, 30), calendar: calendar)
        #expect(loaded.blocks(insta))
    }
}

@Suite("Time limits: config")
struct LimitConfigTests {
    @Test func parsesLimits() throws {
        let c = try Config.parse(Data(#"{"limits": [{"sites": ["instagram.com"], "perHour": 5, "perDay": 20}]}"#.utf8))
        #expect(c.limits == [limit(["instagram.com"], hour: 5, day: 20)])
    }

    @Test(arguments: [
        #"{"limits": {}}"#,
        #"{"limits": [{"sites": ["instagram.com"]}]}"#,                    // no limit given
        #"{"limits": [{"sites": [], "perDay": 20}]}"#,                     // no sites
        #"{"limits": [{"sites": ["red*it.com"], "perDay": 20}]}"#,         // bad rule
        #"{"limits": [{"sites": ["a.com"], "perHour": 61}]}"#,             // > 60
        #"{"limits": [{"sites": ["a.com"], "perHour": 0}]}"#,
        #"{"limits": [{"sites": ["a.com"], "perDay": 1441}]}"#,
        #"{"limits": [{"sites": ["a.com"], "perDay": "20"}]}"#,
        #"{"limits": [{"sites": ["a.com"], "perDay": 20, "perWeek": 1}]}"#, // unknown key
    ])
    func rejectsInvalid(_ json: String) {
        #expect(throws: ConfigError.self) { try Config.parse(Data(json.utf8)) }
    }
}
