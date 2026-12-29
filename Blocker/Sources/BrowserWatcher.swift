import AppKit
import BlockerCore

/// How to find "the URL of the active tab" in one browser's scripting dictionary.
struct Browser: Hashable, Sendable {
    enum TabKey: Hashable, Sendable { case index, uniqueID }

    let name: String
    let bundleID: String
    let tabClass: FourCharCode
    /// Window property holding the active tab.
    let activeTabProperty: FourCharCode
    /// How a tab is addressed: Safari tabs have an index, Chrome tabs a stable id.
    let tabKey: TabKey
    let urlProperty: FourCharCode
    /// Always send YouTube Shorts to the normal player, even outside sessions.
    let redirectsShorts: Bool

    static let safari = Browser(
        name: "Safari", bundleID: "com.apple.Safari",
        tabClass: AE.code("bTab"), activeTabProperty: AE.code("cTab"),
        tabKey: .index, urlProperty: AE.code("pURL"), redirectsShorts: true)

    // Codes from Chrome's scripting dictionary. Not tested on this Mac (Chrome not installed).
    static let chrome = Browser(
        name: "Chrome", bundleID: "com.google.Chrome",
        tabClass: AE.code("CrTb"), activeTabProperty: AE.code("acTa"),
        tabKey: .uniqueID, urlProperty: AE.code("URL "), redirectsShorts: false)

    static let all: [Browser] = [.safari, .chrome]
}

enum BrowserStatus: Equatable, Sendable {
    case notRunning
    case allowed
    case denied
    case notAsked
    case error(String)
}

/// Polls one browser every second on its own serial queue. All mutable state is
/// confined to `queue`.
final class BrowserWatcher: @unchecked Sendable {
    let browser: Browser
    private let queue: DispatchQueue
    private var timer: DispatchSourceTimer?
    /// A URL is redirected if any of these blocks it (a session's rules, used-up limits…).
    private var ruleSets: [RuleSet] = []
    /// Report active-tab URLs every tick (needed to count time-limit usage).
    private var wantsURLs = false
    private var lastStatus: BrowserStatus?
    private var shouldPrompt: Bool
    /// The last Shorts redirect, so a slow page load isn't restarted on every tick.
    private var lastShortsRedirect: (url: String, at: Date)?

    private let timeout: TimeInterval = 2
    private let windowClass = AE.code("cwin")
    private let idProperty = AE.code("ID  ")
    private let indexProperty = AE.code("pidx")

    private let onStatus: @Sendable (Browser, BrowserStatus) -> Void
    private let onRedirect: @Sendable (Browser, String) -> Void
    private let onActiveURLs: @Sendable (Browser, [String]) -> Void

    init(browser: Browser,
         onStatus: @escaping @Sendable (Browser, BrowserStatus) -> Void,
         onRedirect: @escaping @Sendable (Browser, String) -> Void,
         onActiveURLs: @escaping @Sendable (Browser, [String]) -> Void) {
        self.browser = browser
        self.shouldPrompt = browser.redirectsShorts
        self.queue = DispatchQueue(label: "blocker.browser.\(browser.name)", qos: .userInitiated)
        self.onStatus = onStatus
        self.onRedirect = onRedirect
        self.onActiveURLs = onActiveURLs
    }

    func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: 1.0, leeway: .milliseconds(100))
            t.setEventHandler { [weak self] in self?.tick() }
            timer = t
            t.resume()
        }
    }

    /// An empty list stops blocking (permission and Shorts redirects carry on). Having work to
    /// do also allows the one-time Automation prompt if the user hasn't been asked yet.
    func configure(ruleSets: [RuleSet], wantsURLs: Bool) {
        let ruleSets = ruleSets.filter { !$0.sites.isEmpty }
        queue.async { [self] in
            self.ruleSets = ruleSets
            self.wantsURLs = wantsURLs
            if !ruleSets.isEmpty || wantsURLs { shouldPrompt = true }
        }
    }

    func requestPermission() {
        queue.async { [self] in shouldPrompt = true; tick() }
    }

    // MARK: - Queue-confined

    private func tick() {
        // Never launch: only act on an instance that is already running.
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleID)
            .first(where: { !$0.isTerminated }) else {
            report(.notRunning)
            return
        }
        let pid = app.processIdentifier

        var permission = AE.permission(pid: pid, prompt: false)
        if permission == .notAsked, shouldPrompt {
            shouldPrompt = false
            permission = AE.permission(pid: pid, prompt: true) // blocks this queue until answered
        }
        switch permission {
        case .granted: report(.allowed)
        case .denied: report(.denied); return
        case .notAsked: report(.notAsked); return
        case .notRunning: report(.notRunning); return
        case .unknown(let code): report(.error("permission check failed (\(code))")); return
        }

        guard !ruleSets.isEmpty || wantsURLs || browser.redirectsShorts else { return }
        do {
            let urls = try enforce(ruleSets, pid: pid)
            if wantsURLs { onActiveURLs(browser, urls) }
        } catch let failure as AE.Failure where failure.browserGone {
            report(.notRunning)
        } catch let failure as AE.Failure where failure.code == -1743 {
            report(.denied)
        } catch {
            report(.error(String(describing: error)))
        }
    }

    /// Blanks blocked active tabs and redirects Shorts; returns the active tab URLs it saw.
    private func enforce(_ ruleSets: [RuleSet], pid: pid_t) throws -> [String] {
        var seen: [String] = []
        let ids = try AE.get(AE.property(idProperty, of: AE.every(windowClass)), pid: pid, timeout: timeout).items
        for windowID in ids {
            let window = AE.element(windowClass, id: windowID)
            // Resolve the active tab to a stable reference first, then read and (maybe) set
            // the URL of that same tab, so a tab switch in between can't blank the wrong tab.
            let tab: NSAppleEventDescriptor
            do {
                let activeTab = AE.property(browser.activeTabProperty, of: window)
                switch browser.tabKey {
                case .index:
                    let index = try AE.get(AE.property(indexProperty, of: activeTab), pid: pid, timeout: timeout).int32Value
                    tab = AE.element(browser.tabClass, index: index, of: window)
                case .uniqueID:
                    let id = try AE.get(AE.property(idProperty, of: activeTab), pid: pid, timeout: timeout)
                    tab = AE.element(browser.tabClass, id: id, of: window)
                }
            } catch let failure as AE.Failure where !failure.browserGone && failure.code != -1743 {
                continue // e.g. a Settings window, which has no tabs
            }

            let urlSpec = AE.property(browser.urlProperty, of: tab)
            guard let url = try? AE.get(urlSpec, pid: pid, timeout: timeout).stringValue else { continue }
            seen.append(url)
            switch TabAction.decide(url: url, ruleSets: ruleSets, redirectShorts: browser.redirectsShorts) {
            case .leave:
                continue
            case .blank:
                try AE.set(urlSpec, to: NSAppleEventDescriptor(string: "about:blank"), pid: pid, timeout: timeout)
                onRedirect(browser, url)
            case .open(let target):
                if let last = lastShortsRedirect, last.url == url, Date().timeIntervalSince(last.at) < 5 { continue }
                lastShortsRedirect = (url, Date())
                try AE.set(urlSpec, to: NSAppleEventDescriptor(string: target), pid: pid, timeout: timeout)
            }
        }
        return seen
    }

    private func report(_ status: BrowserStatus) {
        guard status != lastStatus else { return }
        lastStatus = status
        onStatus(browser, status)
    }
}
