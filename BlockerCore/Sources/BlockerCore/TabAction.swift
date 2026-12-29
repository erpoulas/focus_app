import Foundation

/// What to do with a browser tab, given its URL.
public enum TabAction: Equatable, Sendable {
    case leave
    case blank
    case open(String)

    /// Blocks come first: a tab is only sent from Shorts to the normal player if no rule
    /// blocks either address.
    public static func decide(url: String, ruleSets: [RuleSet], redirectShorts: Bool) -> TabAction {
        if ruleSets.contains(where: { $0.isBlocked(url) }) { return .blank }
        guard redirectShorts, let target = ShortsRedirect.watchURL(for: url) else { return .leave }
        return ruleSets.contains(where: { $0.isBlocked(target) }) ? .blank : .open(target)
    }
}

public enum ShortsRedirect {
    private static let hosts: Set<String> = ["youtube.com", "m.youtube.com"]
    private static let idCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")

    /// `youtube.com/shorts/ID` → `https://www.youtube.com/watch?v=ID`; nil for anything else.
    /// Video IDs are case-sensitive, so this can't use `SiteRule.normalizePath`.
    public static func watchURL(for url: String) -> String? {
        guard let components = URLComponents(string: url),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              hosts.contains(SiteRule.normalizeHost(host)) else { return nil }
        let parts = components.path.split(separator: "/")
        guard parts.count == 2, parts[0].lowercased() == "shorts",
              parts[1].allSatisfy(idCharacters.contains) else { return nil }
        return "https://www.youtube.com/watch?v=\(parts[1])"
    }
}
