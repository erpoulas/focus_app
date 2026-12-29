import Foundation
import Testing
@testable import BlockerCore

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Athens")!
    return c
}()

private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

private func config(always: [String], allow: [String] = []) -> Config {
    var c = Config()
    c.alwaysBlock = always
    c.allow = allow
    return c
}

private extension LimitTracker {
    func blocks(_ url: String) -> Bool { RuleSet(sites: alwaysBlocked, allow: allow).isBlocked(url) }
}

@Suite("Always blocked")
struct AlwaysBlockTests {
    let reddit = config(always: ["reddit.com"], allow: ["reddit.com/r/*/comments", "reddit.com/comments"])

    @Test func blocksFeedsButNotPosts() {
        var t = LimitTracker()
        t.refresh(config: reddit, now: at(28, 14), calendar: calendar)
        #expect(t.blocks("https://www.reddit.com/"))
        #expect(t.blocks("https://www.reddit.com/r/popular/"))
        #expect(!t.blocks("https://www.reddit.com/r/swift/comments/1abc/title/"))
    }

    @Test func addingAppliesImmediately() {
        var t = LimitTracker()
        t.refresh(config: config(always: []), now: at(28, 14), calendar: calendar)
        t.refresh(config: config(always: ["x.com"]), now: at(28, 14, 5), calendar: calendar)
        #expect(t.blocks("https://x.com/home"))
    }

    @Test func removingWaitsUntilTomorrow() {
        var t = LimitTracker()
        t.refresh(config: reddit, now: at(28, 14), calendar: calendar)
        t.refresh(config: config(always: [], allow: reddit.allow), now: at(28, 14, 5), calendar: calendar)
        #expect(t.blocks("https://www.reddit.com/"))
        t.refresh(config: config(always: [], allow: reddit.allow), now: at(29, 0), calendar: calendar)
        #expect(!t.blocks("https://www.reddit.com/"))
    }

    @Test func oldSavedUsageWithoutTheListStillLoads() throws {
        var t = LimitTracker()
        t.refresh(config: Config(), now: at(28, 14), calendar: calendar)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(t)) as! [String: Any]
        json.removeValue(forKey: "alwaysBlockedToday")
        let old = try JSONSerialization.data(withJSONObject: json)
        let loaded = try JSONDecoder().decode(LimitTracker.self, from: old)
        #expect(loaded.alwaysBlocked.isEmpty)
    }

    @Test func configRoundTrips() throws {
        let parsed = try Config.parse(reddit.jsonData())
        #expect(parsed.alwaysBlock == ["reddit.com"])
    }

    @Test func configRejectsBadEntry() {
        #expect(throws: ConfigError.self) { try Config.parse(Data(#"{"alwaysBlock": ["red*it.com"]}"#.utf8)) }
    }
}
