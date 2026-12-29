import Foundation

/// "Use these sites at most `perHour` minutes each clock hour and `perDay` minutes each day."
public struct TimeLimit: Codable, Equatable, Hashable, Sendable {
    public var sites: [String]
    public var perHour: Int?
    public var perDay: Int?

    public init(sites: [String], perHour: Int? = nil, perDay: Int? = nil) {
        self.sites = sites
        self.perHour = perHour
        self.perDay = perDay
    }

    /// Identifies "the same limit" across edits: its set of sites.
    public var key: String {
        sites.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.sorted().joined(separator: ",")
    }

    /// The stricter of two versions of the same limit, field by field. A missing field
    /// means "no limit", so it's the looser one.
    func stricter(_ other: TimeLimit) -> TimeLimit {
        func pick(_ a: Int?, _ b: Int?) -> Int? {
            switch (a, b) {
            case let (x?, y?): min(x, y)
            case let (x?, nil): x
            case let (nil, y?): y
            case (nil, nil): nil
            }
        }
        return TimeLimit(sites: sites, perHour: pick(perHour, other.perHour), perDay: pick(perDay, other.perDay))
    }
}

/// One limit's state, for the UI. Used times are in seconds.
public struct LimitStatus: Equatable, Sendable, Identifiable {
    public let id: String
    public let sites: [String]
    public let perHour: Int?
    public let perDay: Int?
    public let hourUsed: Int
    public let dayUsed: Int

    public var doneForHour: Bool { perHour.map { hourUsed >= $0 * 60 } ?? false }
    public var doneForToday: Bool { perDay.map { dayUsed >= $0 * 60 } ?? false }
    public var isBlocked: Bool { doneForHour || doneForToday }
}

/// Counts time on limited sites, one second per tick, and says which are used up.
///
/// - The hourly count resets on the clock hour; everything resets at local midnight.
/// - Also tracks the always-blocked list, with the same rule for edits.
/// - Limits are fixed for the day when it starts. Edits that make them stricter apply
///   at once; edits that loosen them (higher minutes, a removed limit, a new allow
///   entry) wait until the next day.
/// - Codable so usage survives quitting and relaunching.
public struct LimitTracker: Codable, Equatable, Sendable {
    public private(set) var day: String?
    public private(set) var hour: Int?
    public private(set) var limits: [TimeLimit] = []
    /// Allow entries in force today.
    public private(set) var allow: [String] = []
    /// Always-blocked sites in force today. Optional in storage so usage files saved
    /// before this existed still load.
    private var alwaysBlockedToday: [String]?
    public var alwaysBlocked: [String] { alwaysBlockedToday ?? [] }
    private var hourUsed: [String: Int] = [:]
    private var dayUsed: [String: Int] = [:]

    public init() {}

    /// Rolls hour/day over and merges in config edits. Call before `record`.
    public mutating func refresh(config: Config, now: Date, calendar: Calendar = .current) {
        let (dayKey, hourNow) = Self.keys(now, calendar)
        if dayKey != day {
            day = dayKey
            hour = hourNow
            limits = config.limits
            allow = config.allow
            alwaysBlockedToday = config.alwaysBlock
            hourUsed = [:]
            dayUsed = [:]
            return
        }
        if hourNow != hour {
            hour = hourNow
            hourUsed = [:]
        }
        for live in config.limits {
            if let i = limits.firstIndex(where: { $0.key == live.key }) {
                limits[i] = limits[i].stricter(live)
            } else {
                limits.append(live)
            }
        }
        let liveAllow = Set(config.allow)
        allow = allow.filter(liveAllow.contains)
        // Additions apply now; removals wait for tomorrow.
        var always = alwaysBlocked
        for site in config.alwaysBlock where !always.contains(site) { always.append(site) }
        alwaysBlockedToday = always
    }

    /// Adds one second to every limit whose sites appear in `activeURLs` (each limit at
    /// most once, however many tabs match). Limits already used up stop counting.
    public mutating func record(activeURLs: [String], now: Date, calendar: Calendar = .current) {
        let (dayKey, hourNow) = Self.keys(now, calendar)
        guard dayKey == day, hourNow == hour, !activeURLs.isEmpty else { return }
        for status in status where !status.isBlocked {
            guard let limit = limits.first(where: { $0.key == status.id }) else { continue }
            let rules = RuleSet(sites: limit.sites, allow: allow)
            if activeURLs.contains(where: rules.isBlocked) {
                hourUsed[status.id, default: 0] += 1
                dayUsed[status.id, default: 0] += 1
            }
        }
    }

    public var status: [LimitStatus] {
        limits.map {
            LimitStatus(id: $0.key, sites: $0.sites, perHour: $0.perHour, perDay: $0.perDay,
                        hourUsed: hourUsed[$0.key] ?? 0, dayUsed: dayUsed[$0.key] ?? 0)
        }
    }

    /// Sites of every limit that's used up; block these (with `allow` still winning).
    public var blockedSites: [String] {
        let done = Set(status.filter(\.isBlocked).map(\.id))
        return limits.filter { done.contains($0.key) }.flatMap(\.sites)
    }

    private static func keys(_ now: Date, _ calendar: Calendar) -> (String, Int) {
        let c = calendar.dateComponents([.year, .month, .day, .hour], from: now)
        return (String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0), c.hour ?? 0)
    }
}
