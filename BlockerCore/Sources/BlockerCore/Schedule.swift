import Foundation

public enum Weekday: Int, CaseIterable, Codable, Sendable {
    // Matches Calendar's `.weekday` numbering.
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday

    private static let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    public var shortName: String { Self.names[rawValue - 1].prefix(3).capitalized }
    /// As written in the config file: "mon", "tue", …
    public var code: String { String(Self.names[rawValue - 1].prefix(3)) }
    /// Monday first, as people usually read a week.
    public static let weekOrder: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]

    /// Accepts the full name or its three-letter abbreviation, any case.
    public init?(name: String) {
        let n = name.trimmingCharacters(in: .whitespaces).lowercased()
        guard let i = Self.names.firstIndex(where: { $0 == n || $0.prefix(3) == n }) else { return nil }
        self.init(rawValue: i + 1)
    }
}

public enum ScheduleError: Error, Equatable, LocalizedError {
    case invalidTime(String)
    case unknownDay(String)
    case noDays
    case emptyWindow

    public var errorDescription: String? {
        switch self {
        case .invalidTime(let t): "Invalid time \"\(t)\" (use HH:MM, 00:00–23:59)"
        case .unknownDay(let d): "Unknown day \"\(d)\" (use mon, tue, … or monday, tuesday, …)"
        case .noDays: "Schedule has no days"
        case .emptyWindow: "Schedule start and end are the same"
        }
    }
}

/// A daily window on selected weekdays. If `end` is earlier than `start`, the window
/// crosses midnight and belongs to the day it starts on: `fri 23:00–07:00` runs from
/// Friday 23:00 to Saturday 07:00. `end` is exclusive.
public struct Schedule: Equatable, Codable, Sendable {
    public let days: Set<Weekday>
    /// Minutes after midnight.
    public let start: Int
    public let end: Int

    public init(days: [String], start: String, end: String) throws {
        guard !days.isEmpty else { throw ScheduleError.noDays }
        var parsed = Set<Weekday>()
        for d in days {
            guard let w = Weekday(name: d) else { throw ScheduleError.unknownDay(d) }
            parsed.insert(w)
        }
        let s = try Self.parseTime(start)
        let e = try Self.parseTime(end)
        guard s != e else { throw ScheduleError.emptyWindow }
        self.days = parsed
        self.start = s
        self.end = e
    }

    /// From the settings window: days and minutes after midnight.
    public init(days: Set<Weekday>, start: Int, end: Int) throws {
        guard !days.isEmpty else { throw ScheduleError.noDays }
        guard (0..<1440).contains(start), (0..<1440).contains(end) else { throw ScheduleError.invalidTime("\(start)") }
        guard start != end else { throw ScheduleError.emptyWindow }
        self.days = days
        self.start = start
        self.end = end
    }

    public static func timeText(_ minutes: Int) -> String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }

    public var crossesMidnight: Bool { end < start }

    /// Human-readable, e.g. "Weekdays · 09:00–17:00" or "Mon, Fri · 23:00–07:00".
    public var summary: String {
        let order: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
        let weekdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
        let dayText: String
        switch days {
        case Set(order): dayText = "Every day"
        case weekdays: dayText = "Weekdays"
        case [.saturday, .sunday]: dayText = "Weekends"
        default: dayText = order.filter(days.contains).map(\.shortName).joined(separator: ", ")
        }
        func time(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
        return "\(dayText) · \(time(start))–\(time(end))"
    }

    public func isActive(at date: Date, calendar: Calendar = .current) -> Bool {
        activeWindowEnd(at: date, calendar: calendar) != nil
    }

    /// The end of the window containing `date`, or `nil` if no window is active.
    public func activeWindowEnd(at date: Date, calendar: Calendar = .current) -> Date? {
        let today = calendar.startOfDay(for: date)
        // A window that started yesterday can still be running this morning.
        for offset in [0, -1] {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let weekday = Weekday(rawValue: calendar.component(.weekday, from: day)),
                  days.contains(weekday),
                  let windowStart = time(start, on: day, calendar: calendar),
                  let endDay = crossesMidnight ? calendar.date(byAdding: .day, value: 1, to: day) : day,
                  let windowEnd = time(end, on: endDay, calendar: calendar),
                  windowStart <= date, date < windowEnd
            else { continue }
            return windowEnd
        }
        return nil
    }

    private func time(_ minutes: Int, on day: Date, calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
    }

    static func parseTime(_ text: String) throws -> Int {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              (1...2).contains(parts[0].count), parts[1].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let h = Int(parts[0]), let m = Int(parts[1]),
              (0..<24).contains(h), (0..<60).contains(m)
        else { throw ScheduleError.invalidTime(text) }
        return h * 60 + m
    }
}
