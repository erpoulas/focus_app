import Foundation

/// One entry from `sites` or `allow`.
///
/// - `reddit.com` matches reddit.com and every subdomain.
/// - `*.tumblr.com` matches subdomains only, not tumblr.com itself.
/// - `reddit.com/r/videos` additionally requires the path to be `/r/videos` or below it,
///   matched on whole segments (so not `/r/videosgames`).
/// - In a path, `*` stands for exactly one whole segment: `reddit.com/r/*/comments`
///   matches any subreddit's post pages.
///
/// Matching is case-insensitive; schemes, ports, a leading `www.` and a trailing dot are ignored.
public struct SiteRule: Equatable, Hashable, Sendable {
    public enum HostPattern: Equatable, Hashable, Sendable {
        case domainAndSubdomains(String)
        case subdomainsOnly(String)
    }

    public let host: HostPattern
    /// Lowercased, percent-decoded, starts with "/", no trailing slash. `nil` = any path.
    public let pathPrefix: String?
    /// `pathPrefix` split on "/"; a "*" segment matches any one segment.
    private let pathSegments: [Substring]

    public init?(_ text: String) {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let scheme = s.range(of: "://") { s = String(s[scheme.upperBound...]) }

        var hostText = s
        var pathText = ""
        if let slash = s.firstIndex(of: "/") {
            hostText = String(s[..<slash])
            pathText = String(s[slash...])
        }

        let subdomainsOnly = hostText.hasPrefix("*.")
        if subdomainsOnly { hostText.removeFirst(2) }
        if let colon = hostText.firstIndex(of: ":") { hostText = String(hostText[..<colon]) }
        hostText = Self.normalizeHost(hostText)
        guard Self.isValidHost(hostText) else { return nil }
        host = subdomainsOnly ? .subdomainsOnly(hostText) : .domainAndSubdomains(hostText)

        guard let path = Self.normalizePath(pathText),
              !path.contains(where: \.isWhitespace) else { return nil }
        let segments = path.split(separator: "/")
        // "*" only as a whole segment; "r/ask*" or "**" are not rules.
        guard segments.allSatisfy({ $0 == "*" || !$0.contains("*") }) else { return nil }
        pathPrefix = path.isEmpty ? nil : path
        pathSegments = segments
    }

    /// Cleans up what someone typed or pasted ("https://www.Reddit.com/r/videos/?x=1")
    /// into the short form ("reddit.com/r/videos"), or nil if it isn't a usable rule.
    public static func tidy(_ text: String) -> String? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let scheme = s.range(of: "://") { s = String(s[scheme.upperBound...]) }
        if let cut = s.firstIndex(where: { $0 == "?" || $0 == "#" }) { s = String(s[..<cut]) }
        if s.hasPrefix("www."), s.count > 4 { s.removeFirst(4) }
        while s.hasSuffix("/") { s.removeLast() }
        guard SiteRule(s) != nil else { return nil }
        return s
    }

    func matches(host urlHost: String, path urlPath: String) -> Bool {
        let hostMatches: Bool
        switch host {
        case .domainAndSubdomains(let d): hostMatches = urlHost == d || urlHost.hasSuffix("." + d)
        case .subdomainsOnly(let d): hostMatches = urlHost.hasSuffix("." + d)
        }
        guard hostMatches else { return false }
        guard !pathSegments.isEmpty else { return true }
        let urlSegments = urlPath.split(separator: "/")
        guard urlSegments.count >= pathSegments.count else { return false }
        return zip(pathSegments, urlSegments).allSatisfy { rule, part in rule == "*" || rule == part }
    }

    // MARK: Normalization shared by rules and URLs

    static func normalizeHost(_ raw: String) -> String {
        var h = raw.lowercased()
        while h.hasSuffix(".") { h.removeLast() }
        if h.hasPrefix("www."), h.count > 4 { h.removeFirst(4) }
        return h
    }

    /// Returns "" for root, `nil` if the path can't be decoded.
    static func normalizePath(_ raw: String) -> String? {
        guard var p = raw.removingPercentEncoding?.lowercased() else { return nil }
        while p.hasSuffix("/") { p.removeLast() }
        return p
    }

    private static let hostChars = Set("abcdefghijklmnopqrstuvwxyz0123456789-.")

    private static func isValidHost(_ h: String) -> Bool {
        !h.isEmpty
            && h.allSatisfy(hostChars.contains)
            && !h.hasPrefix(".") && !h.hasPrefix("-")
            && !h.contains("..")
    }
}

/// A compiled `sites` + `allow` pair. Invalid entries are dropped (see `invalidEntries`).
public struct RuleSet: Equatable, Sendable {
    public let sites: [SiteRule]
    public let allow: [SiteRule]
    public let invalidEntries: [String]

    public init(sites: [String], allow: [String]) {
        var invalid: [String] = []
        func compile(_ list: [String]) -> [SiteRule] {
            list.compactMap { text in
                if let rule = SiteRule(text) { return rule }
                invalid.append(text)
                return nil
            }
        }
        self.sites = compile(sites)
        self.allow = compile(allow)
        self.invalidEntries = invalid
    }

    public static let empty = RuleSet(sites: [], allow: [])

    /// True if `url` is an http(s) URL matched by some site rule and by no allow rule.
    public func isBlocked(_ url: String) -> Bool {
        guard !sites.isEmpty,
              let components = URLComponents(string: url),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let rawHost = components.host, !rawHost.isEmpty,
              let path = SiteRule.normalizePath(components.percentEncodedPath) else { return false }
        let host = SiteRule.normalizeHost(rawHost)

        if allow.contains(where: { $0.matches(host: host, path: path) }) { return false }
        return sites.contains(where: { $0.matches(host: host, path: path) })
    }
}

public enum RuleMatcher {
    /// Pure convenience wrapper; for repeated checks build a `RuleSet` once.
    public static func isBlocked(_ url: String, sites: [String], allow: [String]) -> Bool {
        RuleSet(sites: sites, allow: allow).isBlocked(url)
    }
}
