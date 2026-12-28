import Foundation
import Testing
@testable import BlockerCore

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Athens")!
    return c
}()

/// 2026-12-28 is a Monday.
private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
}

private func config(_ sites: [String], minutes: Int = 25, schedule: Schedule? = nil) -> Config {
    var c = Config()
    c.sites = sites
    c.minutes = minutes
    c.schedule = schedule
    return c
}

private let night = try! Schedule(days: ["mon"], start: "23:00", end: "07:00")
private let t0 = at(28, 12)

private extension BlockSession {
    mutating func tick(_ config: Config, _ now: Date) { update(config: config, now: now, calendar: calendar) }
    func end(_ now: Date) -> Date? { endsAt(at: now, calendar: calendar) }
    func left(_ now: Date) -> TimeInterval { remaining(at: now, calendar: calendar) }
}

@Suite("Block session: manual")
struct ManualSessionTests {
    @Test func startsInactive() {
        let s = BlockSession()
        #expect(!s.isActive)
        #expect(s.rules == nil)
        #expect(s.end(t0) == nil)
    }

    @Test func manualStartSnapshotsConfig() {
        var s = BlockSession()
        let started = s.startManual(config: config(["reddit.com"], minutes: 30), now: t0)
        #expect(started)
        #expect(s.isActive)
        #expect(s.end(t0) == t0.addingTimeInterval(30 * 60))
        #expect(s.rules?.isBlocked("https://reddit.com") == true)
    }

    @Test func configEditsDuringSessionAreIgnored() {
        var s = BlockSession()
        s.startManual(config: config(["reddit.com"]), now: t0)
        s.tick(config(["youtube.com"]), t0.addingTimeInterval(60))
        #expect(s.rules?.isBlocked("https://reddit.com") == true)
        #expect(s.rules?.isBlocked("https://youtube.com") == false)
    }

    @Test func pendingChangesAreReported() {
        var s = BlockSession()
        s.startManual(config: config(["reddit.com"]), now: t0)
        #expect(!s.hasPendingChanges(comparedTo: config(["reddit.com"])))
        #expect(s.hasPendingChanges(comparedTo: config(["youtube.com"])))
    }

    @Test func staysActiveUntilEnd() {
        var s = BlockSession()
        s.startManual(config: config(["reddit.com"], minutes: 1), now: t0)
        s.tick(config([]), t0.addingTimeInterval(59.9))
        #expect(s.isActive)
    }

    @Test func endsAtEndTime() {
        var s = BlockSession()
        s.startManual(config: config(["reddit.com"], minutes: 1), now: t0)
        s.tick(config([]), t0.addingTimeInterval(60))
        #expect(!s.isActive)
        #expect(s.rules == nil)
        #expect(s.end(t0.addingTimeInterval(60)) == nil)
    }

    @Test func nextSessionUsesNewConfig() {
        var s = BlockSession()
        s.startManual(config: config(["reddit.com"], minutes: 1), now: t0)
        s.tick(config(["youtube.com"]), t0.addingTimeInterval(61))
        s.startManual(config: config(["youtube.com"]), now: t0.addingTimeInterval(62))
        #expect(s.rules?.isBlocked("https://youtube.com") == true)
        #expect(s.rules?.isBlocked("https://reddit.com") == false)
    }

    @Test func cannotStartWhileActive() {
        var s = BlockSession()
        s.startManual(config: config(["reddit.com"], minutes: 10), now: t0)
        let restarted = s.startManual(config: config(["youtube.com"], minutes: 60), now: t0.addingTimeInterval(1))
        #expect(!restarted)
        #expect(s.end(t0) == t0.addingTimeInterval(600))
        #expect(s.rules?.isBlocked("https://youtube.com") == false)
    }

    @Test func remainingTime() {
        var s = BlockSession()
        s.startManual(config: config([], minutes: 10), now: t0)
        #expect(s.left(t0.addingTimeInterval(90)) == 510)
        #expect(s.left(t0.addingTimeInterval(9999)) == 0)
        #expect(BlockSession().left(t0) == 0)
    }

    @Test func snapshotKeepsApps() {
        var c = config([])
        c.apps = ["com.example.game"]
        var s = BlockSession()
        s.startManual(config: c, now: t0)
        #expect(s.snapshot?.apps == ["com.example.game"])
    }
}

@Suite("Block session: schedule")
struct ScheduledSessionTests {
    let live = config(["reddit.com"], schedule: night)

    @Test func scheduleStartsBlockAutomatically() {
        var s = BlockSession()
        s.tick(live, at(28, 22, 59))
        #expect(!s.isActive)
        s.tick(live, at(28, 23, 0))
        #expect(s.isActive)
        #expect(s.isScheduled(at: at(28, 23, 0), calendar: calendar))
        #expect(s.end(at(28, 23, 0)) == at(29, 7))
    }

    @Test func scheduledBlockEndsAtWindowEnd() {
        var s = BlockSession()
        s.tick(live, at(28, 23, 30))
        s.tick(live, at(29, 6, 59, 59))
        #expect(s.isActive)
        s.tick(live, at(29, 7))
        #expect(!s.isActive)
    }

    @Test func appLaunchedMidWindowBlocksImmediately() {
        var s = BlockSession()
        s.tick(live, at(29, 3))
        #expect(s.isActive)
    }

    @Test func scheduleEditsDuringBlockCannotEndIt() {
        var s = BlockSession()
        s.tick(live, at(28, 23, 30))
        // Remove the schedule entirely while blocking.
        s.tick(config(["reddit.com"]), at(28, 23, 31))
        #expect(s.isActive)
        #expect(s.end(at(28, 23, 31)) == at(29, 7))
    }

    @Test func liveScheduleDecidesWhenNextBlockStarts() {
        var s = BlockSession()
        s.tick(config(["reddit.com"]), at(28, 23, 30))
        #expect(!s.isActive)
        s.tick(live, at(28, 23, 31))
        #expect(s.isActive)
    }

    @Test func manualSessionRunningIntoScheduleExtendsToWindowEnd() {
        var s = BlockSession()
        s.startManual(config: config(["reddit.com"], minutes: 30, schedule: night), now: at(28, 22, 45))
        #expect(s.end(at(28, 22, 45)) == at(28, 23, 15))
        s.tick(live, at(28, 23, 0))
        #expect(s.end(at(28, 23, 0)) == at(29, 7))
        s.tick(live, at(28, 23, 20))
        #expect(s.isActive)
    }

    @Test func manualSessionOutlastingWindowKeepsBlocking() {
        // 10-hour session from Monday 22:45 runs past the 07:00 window end, to 08:45.
        var s = BlockSession()
        s.startManual(config: config(["reddit.com"], minutes: 600, schedule: night), now: at(28, 22, 45))
        s.tick(live, at(28, 23, 30))
        #expect(s.end(at(28, 23, 30)) == at(29, 8, 45))
        s.tick(live, at(29, 7, 0))
        #expect(s.isActive)
        #expect(!s.isScheduled(at: at(29, 7, 0), calendar: calendar))
        s.tick(live, at(29, 8, 45))
        #expect(!s.isActive)
    }

    @Test func snapshotIsTakenOnceAcrossManualAndSchedule() {
        var s = BlockSession()
        s.startManual(config: config(["reddit.com"], minutes: 30, schedule: night), now: at(28, 22, 45))
        s.tick(config(["youtube.com"], schedule: night), at(28, 23, 5))
        #expect(s.rules?.isBlocked("https://reddit.com") == true)
        #expect(s.rules?.isBlocked("https://youtube.com") == false)
    }

    @Test func cannotStartManualDuringSchedule() {
        var s = BlockSession()
        s.tick(live, at(28, 23, 30))
        let started = s.startManual(config: live, now: at(28, 23, 31))
        #expect(!started)
    }
}

@Suite("Countdown formatting")
struct CountdownTests {
    @Test(arguments: [
        (0.0, "0:00"), (0.2, "0:01"), (59.0, "0:59"), (60.0, "1:00"), (61.5, "1:02"),
        (25 * 60.0, "25:00"), (3600.0, "1:00:00"), (3661.0, "1:01:01"),
    ])
    func formats(_ pair: (TimeInterval, String)) {
        #expect(BlockSession.formatCountdown(pair.0) == pair.1)
    }
}

@Suite("Block session: saving and emergency exit")
struct SessionPersistenceTests {
    let live = config(["reddit.com"], schedule: night)

    @Test func survivesSaveAndLoad() throws {
        var s = BlockSession()
        s.startManual(config: config(["reddit.com"], minutes: 30, schedule: night), now: at(28, 12))
        let loaded = try JSONDecoder().decode(BlockSession.self, from: JSONEncoder().encode(s))
        #expect(loaded == s)
        #expect(loaded.end(at(28, 12)) == at(28, 12, 30))
    }

    @Test func resumedSessionKeepsOldRulesEvenIfConfigChanged() throws {
        var s = BlockSession()
        s.startManual(config: config(["reddit.com"], minutes: 30), now: at(28, 12))
        var loaded = try JSONDecoder().decode(BlockSession.self, from: JSONEncoder().encode(s))
        loaded.tick(config(["youtube.com"]), at(28, 12, 10))
        #expect(loaded.rules?.isBlocked("https://reddit.com") == true)
        loaded.tick(config(["youtube.com"]), at(28, 12, 30))
        #expect(!loaded.isActive)
    }

    @Test func sessionThatExpiredWhileQuitEndsOnFirstTick() throws {
        var s = BlockSession()
        s.startManual(config: config(["reddit.com"], minutes: 30), now: at(28, 12))
        var loaded = try JSONDecoder().decode(BlockSession.self, from: JSONEncoder().encode(s))
        loaded.tick(config(["reddit.com"]), at(28, 15))
        #expect(!loaded.isActive)
    }

    @Test func emergencyExitEndsManualSession() {
        var s = BlockSession()
        s.startManual(config: config(["reddit.com"], minutes: 30), now: at(28, 12))
        s.endEarly(config: config(["reddit.com"]), now: at(28, 12, 5), calendar: calendar)
        #expect(!s.isActive)
        s.tick(config(["reddit.com"]), at(28, 12, 6))
        #expect(!s.isActive)
    }

    @Test func emergencyExitSkipsRestOfScheduleWindow() {
        var s = BlockSession()
        s.tick(live, at(28, 23, 30))
        s.endEarly(config: live, now: at(28, 23, 31), calendar: calendar)
        s.tick(live, at(28, 23, 32))
        #expect(!s.isActive)
        s.tick(live, at(29, 6, 59))
        #expect(!s.isActive)
    }

    @Test func scheduleWorksAgainAfterSkippedWindow() {
        let twoNights = config(["reddit.com"], schedule: try! Schedule(days: ["mon", "tue"], start: "23:00", end: "07:00"))
        var s = BlockSession()
        s.tick(twoNights, at(28, 23, 30))
        s.endEarly(config: twoNights, now: at(28, 23, 31), calendar: calendar)
        s.tick(twoNights, at(29, 7))
        s.tick(twoNights, at(29, 23))
        #expect(s.isActive)
    }

    @Test func manualStartStillWorksDuringSkippedWindow() {
        var s = BlockSession()
        s.tick(live, at(28, 23, 30))
        s.endEarly(config: live, now: at(28, 23, 31), calendar: calendar)
        let started = s.startManual(config: config(["reddit.com"], minutes: 10), now: at(28, 23, 40))
        #expect(started)
        s.tick(live, at(28, 23, 50))
        #expect(!s.isActive)
    }
}
