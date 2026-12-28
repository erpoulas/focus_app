import AppKit
import BlockerCore

/// Closes blocked apps: everything already running when a block starts, then anything
/// launched while it lasts.
@MainActor
final class AppBlocker {
    private var apps: [String] = []
    private var launchObserver: NSObjectProtocol?
    /// PIDs already asked to quit, so a slow quitter isn't asked twice.
    private var closing: Set<pid_t> = []
    var onClosed: ((String) -> Void)?

    /// `nil` or an empty list stops blocking apps.
    func setApps(_ apps: [String]?) {
        self.apps = apps ?? []
        if self.apps.isEmpty {
            stopWatching()
            return
        }
        startWatching()
        NSWorkspace.shared.runningApplications.forEach(closeIfBlocked)
    }

    private func startWatching() {
        guard launchObserver == nil else { return }
        launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated { self?.closeIfBlocked(app) }
        }
    }

    private func stopWatching() {
        if let launchObserver { NSWorkspace.shared.notificationCenter.removeObserver(launchObserver) }
        launchObserver = nil
    }

    private func closeIfBlocked(_ app: NSRunningApplication) {
        guard AppMatcher.shouldBlock(app.bundleIdentifier, apps: apps),
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !app.isTerminated,
              closing.insert(app.processIdentifier).inserted else { return }

        let name = app.localizedName ?? app.bundleIdentifier ?? "app"
        app.terminate()
        onClosed?(name)

        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            MainActor.assumeIsolated {
                if !app.isTerminated { app.forceTerminate() }
                self?.closing.remove(app.processIdentifier)
            }
        }
    }
}
