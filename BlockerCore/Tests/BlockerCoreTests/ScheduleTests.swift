import Foundation
import Testing
@testable import BlockerCore

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Athens")!
    return c
}()

/// 2026-12-28 is a Monday.
private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 12, year: Int = 2026) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

private func schedule(_ days: [String], _ start: String, _ end: String) throws -> Schedule {
    try Schedule(days: days, start: start, end: end)
}

@Suite("Schedule: same-day windows")
struct SameDayScheduleTests {
    @Test func activeInsideWindowOnListedDay() throws {
        let s = try schedule(["mon"], "09:00", "17:00")
        #expect(s.isActive(at: at(28, 9, 0), calendar: calendar))
        #expect(s.isActive(at: at(28, 12, 30), calendar: calendar))
        #expect(s.isActive(at: at(28, 16, 59), calendar: calendar))
    }

    @Test func endIsExclusive() throws {
        let s = try schedule(["mon"], "09:00", "17:00")
        #expect(!s.isActive(at: at(28, 17, 0), calendar: calendar))
        #expect(!s.isActive(at: at(28, 8, 59), calendar: calendar))
    }

    @Test func inactiveOnUnlistedDay() throws {
        let s = try schedule(["mon"], "09:00", "17:00")
        #expect(!s.isActive(at: at(29, 12), calendar: calendar))
    }

    @Test func windowEnd() throws {
        let s = try schedule(["mon"], "09:00", "17:00")
        #expect(s.activeWindowEnd(at: at(28, 10), calendar: calendar) == at(28, 17))
        #expect(s.activeWindowEnd(at: at(28, 18), calendar: calendar) == nil)
    }
}

@Suite("Schedule: windows crossing midnight")
struct OvernightScheduleTests {
    // Belongs to the day it starts: "fri" means Friday 23:00 → Saturday 07:00.
    @Test func activeBeforeMidnightOnStartDay() throws {
        let s = try schedule(["mon"], "23:00", "07:00")
        #expect(s.isActive(at: at(28, 23, 0), calendar: calendar))
        #expect(s.isActive(at: at(28, 23, 59), calendar: calendar))
    }

    @Test func activeAfterMidnightOnFollowingDay() throws {
        let s = try schedule(["mon"], "23:00", "07:00")
        #expect(s.isActive(at: at(29, 0, 0), calendar: calendar))
        #expect(s.isActive(at: at(29, 6, 59), calendar: calendar))
        #expect(!s.isActive(at: at(29, 7, 0), calendar: calendar))
    }

    @Test func morningOfListedDayIsNotCoveredByItsOwnEntry() throws {
        // Monday early morning belongs to Sunday's window, and Sunday isn't listed.
        let s = try schedule(["mon"], "23:00", "07:00")
        #expect(!s.isActive(at: at(28, 3), calendar: calendar))
    }

    @Test func inactiveDuringTheDay() throws {
        let s = try schedule(["mon", "tue"], "23:00", "07:00")
        #expect(!s.isActive(at: at(29, 12), calendar: calendar))
        #expect(!s.isActive(at: at(28, 22, 59), calendar: calendar))
    }

    @Test func crossesWeekBoundary() throws {
        // Sunday 2027-01-03 23:00 → Monday 2027-01-04 07:00
        let s = try schedule(["sun"], "23:00", "07:00")
        #expect(s.isActive(at: at(3, 23, 30, month: 1, year: 2027), calendar: calendar))
        #expect(s.isActive(at: at(4, 6, 0, month: 1, year: 2027), calendar: calendar))
    }

    @Test func crossesYearBoundary() throws {
        // Thursday 2026-12-31 23:00 → Friday 2027-01-01 07:00
        let s = try schedule(["thu"], "23:00", "07:00")
        #expect(s.isActive(at: at(1, 2, month: 1, year: 2027), calendar: calendar))
    }

    @Test func windowEndIsNextMorning() throws {
        let s = try schedule(["mon"], "23:00", "07:00")
        #expect(s.activeWindowEnd(at: at(28, 23, 30), calendar: calendar) == at(29, 7))
        #expect(s.activeWindowEnd(at: at(29, 1), calendar: calendar) == at(29, 7))
    }

    @Test func eachNightIsItsOwnWindow() throws {
        let s = try schedule(["mon", "tue"], "22:00", "08:00")
        #expect(s.activeWindowEnd(at: at(28, 23), calendar: calendar) == at(29, 8))
        #expect(s.activeWindowEnd(at: at(29, 23), calendar: calendar) == at(30, 8))
    }
}

@Suite("Schedule: parsing")
struct ScheduleParsingTests {
    @Test func acceptsDayNameVariants() throws {
        let s = try schedule(["Monday", "TUE", "wed"], "09:00", "10:00")
        #expect(s.days == [.monday, .tuesday, .wednesday])
    }

    @Test func acceptsSingleDigitHour() throws {
        let s = try schedule(["mon"], "9:05", "17:00")
        #expect(s.isActive(at: at(28, 9, 5), calendar: calendar))
        #expect(!s.isActive(at: at(28, 9, 4), calendar: calendar))
    }

    @Test(arguments: [("25:00", "07:00"), ("23:60", "07:00"), ("23", "07:00"), ("ab:cd", "07:00"), ("09:00", "09:00"), ("-1:00", "07:00")])
    func rejectsBadTimes(_ pair: (String, String)) {
        #expect(throws: ScheduleError.self) { try schedule(["mon"], pair.0, pair.1) }
    }

    @Test func rejectsUnknownDay() {
        #expect(throws: ScheduleError.self) { try schedule(["funday"], "09:00", "10:00") }
    }

    @Test func rejectsEmptyDays() {
        #expect(throws: ScheduleError.self) { try schedule([], "09:00", "10:00") }
    }

    @Test func allowsMidnightAsEnd() throws {
        let s = try schedule(["mon"], "20:00", "00:00")
        #expect(s.isActive(at: at(28, 23, 59), calendar: calendar))
        #expect(!s.isActive(at: at(29, 0, 0), calendar: calendar))
    }
}

@Suite("Schedule: summary")
struct ScheduleSummaryTests {
    @Test(arguments: [
        (["mon", "tue", "wed", "thu", "fri"], "Weekdays · 09:00–17:00"),
        (["sat", "sun"], "Weekends · 09:00–17:00"),
        (["mon", "tue", "wed", "thu", "fri", "sat", "sun"], "Every day · 09:00–17:00"),
        (["fri", "mon"], "Mon, Fri · 09:00–17:00"),
    ])
    func describes(_ pair: ([String], String)) throws {
        #expect(try Schedule(days: pair.0, start: "9:00", end: "17:00").summary == pair.1)
    }
}
