import Foundation

public struct ConfigError: Error, Equatable, LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// Contents of ~/.config/blocker/config.json. Every key is optional; unknown keys are
/// rejected so a typo like "site" doesn't silently block nothing.
public struct Config: Equatable, Codable, Sendable {
    public static let defaultMinutes = 25
    public static let minutesRange = 1...1440

    public var sites: [String] = []
    public var allow: [String] = []
    /// Bundle identifiers, e.g. "com.valvesoftware.steam".
    public var apps: [String] = []
    public var minutes: Int = Config.defaultMinutes
    public var schedule: Schedule?
    /// Daily/hourly time budgets; apply all the time, not just during a block.
    public var limits: [TimeLimit] = []
    /// Blocked at all times, not just during a block (with `allow` still winning).
    public var alwaysBlock: [String] = []

    public init() {}

    public var rules: RuleSet { RuleSet(sites: sites, allow: allow) }

    /// The config as the file format `parse` reads, pretty-printed.
    public func jsonData() -> Data {
        var object: [String: Any] = [
            "sites": sites, "allow": allow, "apps": apps, "minutes": minutes, "alwaysBlock": alwaysBlock,
            "limits": limits.map { limit -> [String: Any] in
                var l: [String: Any] = ["sites": limit.sites]
                if let h = limit.perHour { l["perHour"] = h }
                if let d = limit.perDay { l["perDay"] = d }
                return l
            },
        ]
        if let schedule {
            object["schedule"] = [
                "days": Weekday.weekOrder.filter(schedule.days.contains).map(\.code),
                "start": Schedule.timeText(schedule.start),
                "end": Schedule.timeText(schedule.end),
            ]
        } else {
            object["schedule"] = NSNull()
        }
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return data + Data("\n".utf8)
    }

    public static let sample = """
    {
      "sites": ["reddit.com", "youtube.com", "*.tumblr.com"],
      "allow": ["reddit.com/r/swift"],
      "apps": [],
      "minutes": 25,
      "schedule": null,
      "limits": []
    }

    """

    private static let keys: Set = ["sites", "allow", "apps", "minutes", "schedule", "limits", "alwaysBlock"]
    private static let limitKeys: Set = ["sites", "perHour", "perDay"]
    private static let scheduleKeys: Set = ["days", "start", "end"]

    public static func parse(_ data: Data) throws -> Config {
        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: data)
        } catch {
            let detail = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String
            throw ConfigError("Invalid JSON" + (detail.map { ": \($0)" } ?? ""))
        }
        guard let object = root as? [String: Any] else {
            throw ConfigError("Config must be a JSON object { … }")
        }
        if let unknown = Set(object.keys).subtracting(keys).sorted().first {
            throw ConfigError("Unknown key \"\(unknown)\" (expected: \(keys.sorted().joined(separator: ", ")))")
        }

        var config = Config()
        config.sites = try stringList(object, "sites")
        config.allow = try stringList(object, "allow")
        config.apps = try stringList(object, "apps")
        config.alwaysBlock = try stringList(object, "alwaysBlock")
        if let bad = RuleSet(sites: config.alwaysBlock, allow: []).invalidEntries.first {
            throw ConfigError("Invalid site rule \"\(bad)\" in alwaysBlock")
        }

        let compiled = config.rules
        if let bad = compiled.invalidEntries.first {
            throw ConfigError("Invalid site rule \"\(bad)\"")
        }
        if let bad = config.apps.first(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty || $0.contains(where: \.isWhitespace) }) {
            throw ConfigError("Invalid app bundle ID \"\(bad)\"")
        }
        if let bad = AppMatcher.protectedEntries(in: config.apps).first {
            throw ConfigError("\"\(bad)\" can't be blocked: it's part of macOS or Blocker itself")
        }

        if let value = object["minutes"] {
            guard let number = value as? NSNumber,
                  CFGetTypeID(number) != CFBooleanGetTypeID(),
                  number.doubleValue == number.doubleValue.rounded(),
                  minutesRange.contains(number.intValue) else {
                throw ConfigError("\"minutes\" must be a whole number from \(minutesRange.lowerBound) to \(minutesRange.upperBound)")
            }
            config.minutes = number.intValue
        }

        if let value = object["schedule"], !(value is NSNull) {
            guard let s = value as? [String: Any] else {
                throw ConfigError("\"schedule\" must be an object like {\"days\": [\"mon\"], \"start\": \"09:00\", \"end\": \"17:00\"}, or null")
            }
            if let unknown = Set(s.keys).subtracting(scheduleKeys).sorted().first {
                throw ConfigError("Unknown key \"\(unknown)\" in schedule")
            }
            guard let days = s["days"] as? [String] else { throw ConfigError("schedule.days must be a list of day names") }
            guard let start = s["start"] as? String else { throw ConfigError("schedule.start must be a time like \"09:00\"") }
            guard let end = s["end"] as? String else { throw ConfigError("schedule.end must be a time like \"17:00\"") }
            do {
                config.schedule = try Schedule(days: days, start: start, end: end)
            } catch {
                throw ConfigError("Schedule: " + error.localizedDescription)
            }
        }
        if let value = object["limits"] {
            guard let list = value as? [Any] else {
                throw ConfigError("\"limits\" must be a list like [{\"sites\": [\"instagram.com\"], \"perHour\": 5, \"perDay\": 20}]")
            }
            config.limits = try list.map(parseLimit)
        }
        return config
    }

    private static func parseLimit(_ value: Any) throws -> TimeLimit {
        guard let object = value as? [String: Any] else { throw ConfigError("Each limit must be an object with \"sites\"") }
        if let unknown = Set(object.keys).subtracting(limitKeys).sorted().first {
            throw ConfigError("Unknown key \"\(unknown)\" in limits (expected: sites, perHour, perDay)")
        }
        let sites = try stringList(object, "sites")
        guard !sites.isEmpty else { throw ConfigError("A limit has no \"sites\"") }
        if let bad = RuleSet(sites: sites, allow: []).invalidEntries.first {
            throw ConfigError("Invalid site rule \"\(bad)\" in limits")
        }
        let perHour = try minutesField(object, "perHour", 1...60)
        let perDay = try minutesField(object, "perDay", 1...1440)
        guard perHour != nil || perDay != nil else {
            throw ConfigError("The limit for \(sites.joined(separator: ", ")) needs \"perHour\" and/or \"perDay\"")
        }
        return TimeLimit(sites: sites, perHour: perHour, perDay: perDay)
    }

    private static func minutesField(_ object: [String: Any], _ key: String, _ range: ClosedRange<Int>) throws -> Int? {
        guard let value = object[key] else { return nil }
        guard let n = wholeNumber(value), range.contains(n) else {
            throw ConfigError("\"\(key)\" must be a whole number of minutes from \(range.lowerBound) to \(range.upperBound)")
        }
        return n
    }

    private static func wholeNumber(_ value: Any) -> Int? {
        guard let number = value as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue == number.doubleValue.rounded() else { return nil }
        return number.intValue
    }

    private static func stringList(_ object: [String: Any], _ key: String) throws -> [String] {
        guard let value = object[key] else { return [] }
        guard let list = value as? [String] else { throw ConfigError("\"\(key)\" must be a list of strings") }
        return list
    }
}
