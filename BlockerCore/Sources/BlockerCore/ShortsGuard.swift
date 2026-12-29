import Foundation

/// Allows one YouTube Short at a time: opening one is fine, moving straight from it to
/// another (swiping) is not. Going to any other page in between starts afresh.
///
/// It doesn't send Shorts to the normal player, because YouTube sends signed-in people
/// straight back to the Shorts player.
public struct ShortsGuard: Sendable {
    private struct Place: Equatable, Sendable {
        let tab: Int
        let id: String
    }
    /// The Short last seen in each window's active tab.
    private var last: [Int: Place] = [:]

    public init() {}

    /// Call on every check with a window's active tab. True if the tab moved from one
    /// Short directly to another and should be blanked.
    public mutating func isSwipe(url: String, window: Int, tab: Int) -> Bool {
        guard let id = Self.shortID(in: url) else {
            last[window] = nil
            return false
        }
        if let previous = last[window], previous.tab == tab, previous.id != id {
            last[window] = nil
            return true
        }
        last[window] = Place(tab: tab, id: id)
        return false
    }

    /// Forgets closed windows.
    public mutating func keep(windows: Set<Int>) {
        last = last.filter { windows.contains($0.key) }
    }

    /// The ID in `youtube.com/shorts/ID`, or nil. IDs are case-sensitive, so this can't use
    /// `SiteRule.normalizePath`.
    static func shortID(in url: String) -> String? {
        guard let components = URLComponents(string: url),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host,
              ["youtube.com", "m.youtube.com"].contains(SiteRule.normalizeHost(host)) else { return nil }
        let parts = components.path.split(separator: "/")
        guard parts.count == 2, parts[0].lowercased() == "shorts" else { return nil }
        return String(parts[1])
    }
}
