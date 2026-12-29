import AppKit
import BlockerCore
import Observation

@MainActor @Observable
final class AppModel {
    static let configURL = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: ".config/blocker/config.json")
    static let usageURL = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/Blocker/usage.json")
    static let sessionURL = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/Blocker/session.json")

    /// For the app delegate, which decides whether quitting is allowed.
    private(set) static weak var shared: AppModel?

    // Config: `config` is always the last *valid* one; `configError` describes the file
    // as it is now, if it's broken.
    private(set) var config = Config()
    private(set) var configError: String?

    private(set) var session = BlockSession()
    private(set) var now = Date()

    private(set) var browserStatus: [Browser: BrowserStatus] = [:]
    /// The most recent site or app blocked during this session, for the panel.
    private(set) var lastRedirect: String?
    /// Time-limit usage; saved to disk so quitting doesn't reset it.
    private(set) var limits = LimitTracker()

    private var watchers: [BrowserWatcher] = []
    private var clock: Timer?
    private var configStamp: ConfigStamp?
    private var enforcedRules: [RuleSet]?
    private var enforcedWantsURLs: Bool?
    /// Latest active-tab URLs per browser, with when they were seen.
    private var activeURLs: [Browser: (urls: [String], seen: Date)] = [:]
    private var lastSavedLimits: LimitTracker?
    private var lastSavedSession: SavedSession?
    private var enforcedApps: [String]?
    private let appBlocker = AppBlocker()

    init() {
        ensureConfigExists()
        reloadConfigIfChanged()
        loadUsage()
        loadSession()
        Self.shared = self

        watchers = Browser.all.map { browser in
            BrowserWatcher(
                browser: browser,
                onStatus: { [weak self] b, s in Task { @MainActor in self?.browserStatus[b] = s } },
                onRedirect: { [weak self] _, url in
                    var host = URLComponents(string: url)?.host ?? url
                    if host.hasPrefix("www.") { host.removeFirst(4) }
                    Task { @MainActor in self?.lastRedirect = host }
                },
                onActiveURLs: { [weak self] b, urls in
                    Task { @MainActor in self?.activeURLs[b] = (urls, Date()) }
                })
        }
        watchers.forEach { $0.start() }
        appBlocker.onClosed = { [weak self] name in self?.lastRedirect = name }

        // .common mode so the countdown keeps ticking while the menu is open.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer

        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveUsageIfNeeded(force: true) }
        }
    }

    // MARK: State for the UI

    var isBlocking: Bool { session.isActive }
    var timeLeft: String { BlockSession.formatCountdown(session.remaining(at: now)) }
    var pendingChanges: Bool { session.hasPendingChanges(comparedTo: config) }
    var isScheduled: Bool { session.isScheduled(at: now) }
    /// Clock time the block ends, e.g. "07:00".
    var endTime: String {
        session.endsAt(at: now)?.formatted(date: .omitted, time: .shortened) ?? ""
    }

    struct Problem: Identifiable {
        enum Fix { case askPermission, openSettings, openConfig, none }
        let id: String
        let title: String
        let detail: String
        let fix: Fix
    }

    /// Everything that needs attention, in plain language. Empty when all is well.
    var problems: [Problem] {
        var result: [Problem] = []
        func names(_ match: (BrowserStatus) -> Bool) -> String {
            Browser.all.filter { browserStatus[$0].map(match) ?? false }.map(\.name).joined(separator: " and ")
        }

        let denied = names { $0 == .denied }
        if !denied.isEmpty {
            result.append(Problem(
                id: "denied", title: "Blocker can't control \(denied)",
                detail: "Blocked sites will stay open. In Settings, turn on \(denied) under Blocker.",
                fix: .openSettings))
        }
        let notAsked = names { $0 == .notAsked }
        if !notAsked.isEmpty {
            result.append(Problem(
                id: "notAsked", title: "Blocker needs permission",
                detail: "Allow Blocker to control \(notAsked) so it can close blocked sites.",
                fix: .askPermission))
        }
        for browser in Browser.all {
            if case .error(let message)? = browserStatus[browser] {
                result.append(Problem(
                    id: "error-\(browser.name)", title: "Trouble talking to \(browser.name)",
                    detail: message, fix: .none))
            }
        }
        if let configError {
            result.append(Problem(
                id: "config", title: "There's a mistake in your settings file",
                detail: "\(configError)\nBlocker is still using your previous settings. Changing anything in Settings will fix the file.",
                fix: .openConfig))
        }
        return result
    }

    // MARK: Actions

    func startSession() {
        reloadConfigIfChanged()
        now = Date()
        guard session.startManual(config: config, now: now) else { return }
        applyRules()
        saveSessionIfChanged()
    }

    /// Ends the block now. Only reachable after typing the emergency code.
    func endBlockEarly() {
        now = Date()
        session.endEarly(config: config, now: now)
        applyRules()
        saveSessionIfChanged()
    }

    /// Writes settings to the config file. Same rules as editing the file by hand: during
    /// a block the changes wait until it ends.
    func save(_ newConfig: Config) {
        do {
            try FileManager.default.createDirectory(at: Self.configURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try newConfig.jsonData().write(to: Self.configURL, options: .atomic)
        } catch {
            configError = "Couldn't save settings: \(error.localizedDescription)"
            return
        }
        reloadConfigIfChanged()
    }

    func showConfigFile() {
        ensureConfigExists()
        NSWorkspace.shared.activateFileViewerSelecting([Self.configURL])
    }

    /// Outside a block, asks before quitting so a stray click doesn't close Blocker.
    func confirmQuit() {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Quit Blocker?"
        alert.informativeText = "Nothing will be blocked until you open Blocker again or log in."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { NSApp.terminate(nil) }
    }

    func requestAutomation() { watchers.forEach { $0.requestPermission() } }

    func openConfig() {
        ensureConfigExists()
        NSWorkspace.shared.open(Self.configURL)
    }

    func openAutomationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }

    // MARK: Clock

    private func tick() {
        now = Date()
        reloadConfigIfChanged()
        session.update(config: config, now: now)
        saveSessionIfChanged()
        countLimitUsage()
        applyRules()
    }

    private func countLimitUsage() {
        limits.refresh(config: config, now: now)
        // Ignore reports older than a few seconds (browser quit, or its check is stuck).
        let fresh = activeURLs.values.filter { now.timeIntervalSince($0.seen) < 3 }.flatMap(\.urls)
        limits.record(activeURLs: fresh, now: now)
        saveUsageIfNeeded()
    }

    /// Pushes the rules in force (the session's frozen rules, plus used-up time limits)
    /// to the browser watchers and app blocker when they change.
    private func applyRules() {
        var ruleSets: [RuleSet] = []
        if let rules = session.rules { ruleSets.append(rules) }
        let limitSites = limits.blockedSites
        if !limitSites.isEmpty { ruleSets.append(RuleSet(sites: limitSites, allow: limits.allow)) }
        if !limits.alwaysBlocked.isEmpty { ruleSets.append(RuleSet(sites: limits.alwaysBlocked, allow: limits.allow)) }
        let wantsURLs = !limits.limits.isEmpty
        if ruleSets != enforcedRules || wantsURLs != enforcedWantsURLs {
            enforcedRules = ruleSets
            enforcedWantsURLs = wantsURLs
            watchers.forEach { $0.configure(ruleSets: ruleSets, wantsURLs: wantsURLs) }
        }
        let apps = session.snapshot?.apps
        if apps != enforcedApps {
            enforcedApps = apps
            appBlocker.setApps(apps)
        }
        if !session.isActive { lastRedirect = nil }
    }

    // MARK: Session file

    /// The session plus its end time, which scripts/uninstall.sh reads (`activeUntil`).
    private struct SavedSession: Codable, Equatable {
        var session: BlockSession
        var activeUntil: Double?
    }

    private func loadSession() {
        guard let data = try? Data(contentsOf: Self.sessionURL),
              let saved = try? JSONDecoder().decode(SavedSession.self, from: data) else { return }
        session = saved.session
        lastSavedSession = saved
    }

    /// Written whenever the session or its end time changes, so a relaunch resumes it.
    private func saveSessionIfChanged() {
        let saved = SavedSession(session: session, activeUntil: session.endsAt(at: now)?.timeIntervalSince1970)
        guard saved != lastSavedSession else { return }
        do {
            try FileManager.default.createDirectory(at: Self.sessionURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: Self.sessionURL, options: .atomic)
            lastSavedSession = saved
        } catch {
            // Retried on the next tick.
        }
    }

    // MARK: Usage file

    private func loadUsage() {
        guard let data = try? Data(contentsOf: Self.usageURL),
              let saved = try? JSONDecoder().decode(LimitTracker.self, from: data) else { return }
        limits = saved
        lastSavedLimits = saved
    }

    /// Saves at most every 5 seconds of counting, and immediately when a limit runs out.
    private func saveUsageIfNeeded(force: Bool = false) {
        guard limits != lastSavedLimits else { return }
        let newlyBlocked = limits.blockedSites != lastSavedLimits?.blockedSites
        guard force || newlyBlocked || Int(now.timeIntervalSince1970) % 5 == 0 else { return }
        do {
            try FileManager.default.createDirectory(at: Self.usageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(limits).write(to: Self.usageURL, options: .atomic)
            lastSavedLimits = limits
        } catch {
            // Not fatal: counting continues in memory; the next save retries.
        }
    }

    // MARK: Config file

    private struct ConfigStamp: Equatable {
        let modified: Date?
        let size: Int?
        let inode: Int?
    }

    /// Checked every second. Comparing modification date, size and inode catches both
    /// in-place writes and editors that save by replacing the file.
    private func reloadConfigIfChanged() {
        let attrs = try? FileManager.default.attributesOfItem(atPath: Self.configURL.path)
        let stamp = ConfigStamp(
            modified: attrs?[.modificationDate] as? Date,
            size: (attrs?[.size] as? NSNumber)?.intValue,
            inode: (attrs?[.systemFileNumber] as? NSNumber)?.intValue)
        guard stamp != configStamp else { return }
        configStamp = stamp

        guard attrs != nil else {
            configError = "Config file is missing. Using the last valid config."
            return
        }
        do {
            config = try Config.parse(Data(contentsOf: Self.configURL))
            configError = nil
        } catch {
            configError = error.localizedDescription
        }
    }

    private func ensureConfigExists() {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: Self.configURL.path) else { return }
        try? fm.createDirectory(at: Self.configURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Config.sample.write(to: Self.configURL, atomically: true, encoding: .utf8)
    }
}
