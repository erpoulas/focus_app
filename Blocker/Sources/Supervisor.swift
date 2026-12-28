import AppKit

/// Keeps exactly one copy of Blocker running, and makes it the one launchd watches.
///
/// launchd starts Blocker at login and restarts it if it's killed, but not after a normal
/// quit (see scripts/install.sh). If Blocker is opened another way — Finder, Spotlight —
/// it asks launchd to start the watched copy and exits.
enum Supervisor {
    static let label = "local.blocker"

    /// launchd sets XPC_SERVICE_NAME to the job label for processes it starts.
    static var startedByLaunchd: Bool {
        ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == label
    }

    static func takeOverOrExit() {
        if !startedByLaunchd, agentLoaded() {
            launchctl("kickstart", "gui/\(getuid())/\(label)")
            exit(0)
        }
        // A copy that's just handing over may still be exiting; give it a moment.
        let me = ProcessInfo.processInfo.processIdentifier
        let bundleID = Bundle.main.bundleIdentifier ?? label
        for _ in 0..<30 {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != me && !$0.isTerminated }
            if others.isEmpty { return }
            usleep(100_000)
        }
        exit(0) // another copy is already running
    }

    private static func agentLoaded() -> Bool {
        launchctl("print", "gui/\(getuid())/\(label)") == 0
    }

    @discardableResult
    private static func launchctl(_ args: String...) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }
}

/// Refuses to quit during a block, except when macOS is logging out or shutting down.
/// (A force quit kills the process instead, and launchd brings it straight back.)
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let blocking = MainActor.assumeIsolated { AppModel.shared?.isBlocking ?? false }
        guard blocking, !Self.isSystemQuit() else { return .terminateNow }
        return .terminateCancel
    }

    /// Logout, restart and shutdown send "quit" with a reason attached; other quits don't.
    private static func isSystemQuit() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        let why = AE.code("why?")
        return event.attributeDescriptor(forKeyword: why) != nil || event.paramDescriptor(forKeyword: why) != nil
    }
}
