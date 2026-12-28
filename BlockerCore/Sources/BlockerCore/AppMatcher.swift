/// Decides which running apps to close. Bundle IDs compare case-insensitively (as
/// LaunchServices does) and must match exactly.
public enum AppMatcher {
    /// Never closed, even if listed: closing these would break the session or Blocker itself.
    public static let protected: Set<String> = [
        "com.apple.finder",
        "com.apple.dock",
        "com.apple.loginwindow",
        "com.apple.systemuiserver",
        "com.apple.controlcenter",
        "com.apple.windowmanager",
        "com.apple.notificationcenterui",
        "com.apple.securityagent",
        "com.apple.systempreferences",
        "local.blocker",
    ]

    public static func shouldBlock(_ bundleID: String?, apps: [String]) -> Bool {
        guard let id = bundleID?.lowercased(), !id.isEmpty, !protected.contains(id) else { return false }
        return apps.contains { $0.lowercased() == id }
    }

    public static func protectedEntries(in apps: [String]) -> [String] {
        apps.filter { protected.contains($0.lowercased()) }
    }
}
