import Foundation
import Testing
@testable import BlockerCore

private func parse(_ json: String) throws -> Config {
    try Config.parse(Data(json.utf8))
}

@Suite("Config")
struct ConfigTests {
    @Test func parsesFullConfig() throws {
        let c = try parse("""
        {
          "sites": ["reddit.com", "*.tumblr.com"],
          "allow": ["reddit.com/r/swift"],
          "apps": ["com.valvesoftware.steam"],
          "minutes": 45,
          "schedule": { "days": ["mon", "fri"], "start": "23:00", "end": "07:00" }
        }
        """)
        #expect(c.sites == ["reddit.com", "*.tumblr.com"])
        #expect(c.allow == ["reddit.com/r/swift"])
        #expect(c.apps == ["com.valvesoftware.steam"])
        #expect(c.minutes == 45)
        #expect(c.schedule?.days == [.monday, .friday])
        #expect(c.rules.isBlocked("https://reddit.com/"))
        #expect(!c.rules.isBlocked("https://reddit.com/r/swift"))
    }

    @Test func everythingIsOptional() throws {
        let c = try parse("{}")
        #expect(c.sites.isEmpty && c.allow.isEmpty && c.apps.isEmpty)
        #expect(c.minutes == Config.defaultMinutes)
        #expect(c.schedule == nil)
    }

    @Test func toleratesTrailingComma() throws {
        #expect(try parse(#"{"sites": ["a.com",],}"#).sites == ["a.com"])
    }

    @Test func nullScheduleMeansNone() throws {
        #expect(try parse(#"{"schedule": null}"#).schedule == nil)
    }

    @Test(arguments: [
        "",                                   // empty file
        "{",                                  // truncated
        "[]",                                 // not an object
        #"{"sites": "reddit.com"}"#,          // wrong type
        #"{"minutes": 0}"#,                   // out of range
        #"{"minutes": 2000}"#,
        #"{"minutes": 1.5}"#,
        #"{"site": ["reddit.com"]}"#,         // typo'd key
        #"{"sites": ["red*it.com"]}"#,        // invalid rule
        #"{"allow": [""]}"#,
        #"{"apps": [""]}"#,
        #"{"apps": ["com.apple.finder"]}"#,   // protected
        #"{"schedule": {"days": ["mon"], "start": "25:00", "end": "07:00"}}"#,
        #"{"schedule": {"days": ["mon"], "start": "09:00"}}"#,
    ])
    func rejectsInvalid(_ json: String) {
        #expect(throws: ConfigError.self) { try parse(json) }
    }

    @Test func errorMessagesAreReadable() {
        do {
            _ = try parse(#"{"sites": ["red*it.com"], "sitez": []}"#)
            Issue.record("expected error")
        } catch {
            let message = (error as? ConfigError)?.message ?? ""
            #expect(message.contains("sitez"))
        }
        do {
            _ = try parse(#"{"sites": ["red*it.com"]}"#)
            Issue.record("expected error")
        } catch {
            #expect((error as? ConfigError)?.message.contains("red*it.com") == true)
        }
    }
}
