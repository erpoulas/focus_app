import Foundation

/// Whether a block is running, and the rules frozen for it.
///
/// A block runs while a manual session is running OR a schedule window is open, and
/// lasts until the later of the two ends. When a block starts, the config is copied into
/// `snapshot`; later edits (including to the schedule) are ignored until the block ends.
/// Pure value type: the caller supplies the clock and calendar.
public struct BlockSession: Equatable, Codable, Sendable {
    public private(set) var snapshot: Config?
    /// End of the manual session, if one is running.
    public private(set) var manualEnd: Date?
    /// After an emergency exit, schedules may not start a new block before this time.
    public private(set) var scheduleSkippedUntil: Date?

    public init() {}

    public var isActive: Bool { snapshot != nil }
    public var rules: RuleSet? { snapshot?.rules }

    /// Starts a manual session of `config.minutes`. Returns false if a block is already running.
    @discardableResult
    public mutating func startManual(config: Config, now: Date) -> Bool {
        guard !isActive else { return false }
        snapshot = config
        manualEnd = now.addingTimeInterval(TimeInterval(config.minutes * 60))
        return true
    }

    /// Advances the clock. `config` is the latest valid config: its schedule decides when
    /// the *next* block starts. A running block follows its own snapshot's schedule.
    public mutating func update(config: Config, now: Date, calendar: Calendar = .current) {
        if let end = manualEnd, now >= end { manualEnd = nil }

        if isActive, manualEnd == nil, !isScheduled(at: now, calendar: calendar) {
            snapshot = nil
        }
        if let skip = scheduleSkippedUntil, now >= skip { scheduleSkippedUntil = nil }
        if !isActive, scheduleSkippedUntil == nil,
           config.schedule?.isActive(at: now, calendar: calendar) == true {
            snapshot = config
        }
    }

    /// Emergency exit: ends the block now. If a schedule window is open (in the frozen
    /// rules or the live config), the rest of that window is skipped too, so the block
    /// doesn't restart a second later. Manual sessions can still be started.
    public mutating func endEarly(config: Config, now: Date, calendar: Calendar = .current) {
        let windowEnds = [snapshot?.schedule, config.schedule]
            .compactMap { $0?.activeWindowEnd(at: now, calendar: calendar) }
        snapshot = nil
        manualEnd = nil
        scheduleSkippedUntil = windowEnds.max()
    }

    /// True if the snapshot's schedule window is open at `now`.
    public func isScheduled(at now: Date, calendar: Calendar = .current) -> Bool {
        snapshot?.schedule?.isActive(at: now, calendar: calendar) == true
    }

    /// When the block will end, given no further changes.
    public func endsAt(at now: Date, calendar: Calendar = .current) -> Date? {
        guard isActive else { return nil }
        let windowEnd = snapshot?.schedule?.activeWindowEnd(at: now, calendar: calendar)
        switch (manualEnd, windowEnd) {
        case let (m?, w?): return max(m, w)
        case let (m?, nil): return m
        case let (nil, w?): return w
        case (nil, nil): return nil
        }
    }

    public func remaining(at now: Date, calendar: Calendar = .current) -> TimeInterval {
        guard let end = endsAt(at: now, calendar: calendar) else { return 0 }
        return max(0, end.timeIntervalSince(now))
    }

    /// True if the live config differs from the rules in force, i.e. edits are waiting.
    public func hasPendingChanges(comparedTo config: Config) -> Bool {
        guard var snapshot else { return false }
        snapshot.limits = config.limits // limits aren't part of a block
        return snapshot != config
    }

    /// "m:ss" or "h:mm:ss", rounding up so it never shows 0:00 while still blocking.
    public static func formatCountdown(_ interval: TimeInterval) -> String {
        let total = Int(interval.rounded(.up))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
