import AppKit
import Dispatch

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Only true after Touch ID on "Quit", or when macOS is logging out / shutting down.
    static var allowTerminate = false

    private let monitor = AppMonitor()
    private var sigtermSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if SingleInstance.shouldExit() {
            AppDelegate.allowTerminate = true
            NSApp.terminate(nil)
            return
        }

        // Let logout / restart / shutdown through.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main
        ) { _ in
            AppDelegate.allowTerminate = true
        }

        // applicationShouldTerminate only runs for Apple-Event quits (⌘Q, Dock, AppleScript).
        // A plain `kill`/`pkill` sends SIGTERM straight to the process and skips it entirely,
        // so we have to intercept that signal ourselves to keep the Touch ID gate meaningful.
        installSignalGuard()

        monitor.start(controller: LockController.shared)

        // Start in a safe state: everything locked, locked apps hidden.
        LockController.shared.lockAll()
        LockController.shared.checkFrontmost()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Blocks normal "Quit" from Activity Monitor / AppleScript.
        // Force Quit (SIGKILL) can't be blocked — the KeepAlive agent restarts us instead.
        AppDelegate.allowTerminate ? .terminateNow : .terminateCancel
    }

    /// `kill`/`pkill` send SIGTERM directly to the process, bypassing the Apple-Event
    /// path that `applicationShouldTerminate` guards. Ignore it at the OS level and
    /// only honor it once something has already set `allowTerminate` (quit-with-auth,
    /// power-off, or the single-instance handoff).
    private func installSignalGuard() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler {
            if AppDelegate.allowTerminate { NSApp.terminate(nil) }
        }
        source.resume()
        sigtermSource = source
    }

    /// Menu bar "Quit…" → Touch ID first.
    static func quitWithAuth() {
        Task { @MainActor in
            let ok = await AuthService.authenticate(reason: "quit App Locker")
            guard ok else { return }
            AppDelegate.allowTerminate = true
            NSApp.terminate(nil)
        }
    }
}

/// Makes sure only one App Locker runs. If the launchd agent starts a copy while
/// a manually-launched copy is running, the launchd copy wins (it has auto-restart).
enum SingleInstance {
    static let agentLabel = "com.toan.applocker.agent"
    private static let handoff = Notification.Name("com.toan.applocker.handoff")

    static var launchedByLaunchd: Bool {
        ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == agentLabel
    }

    /// Returns true if THIS process should exit.
    static func shouldExit() -> Bool {
        let me = NSRunningApplication.current.processIdentifier
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != me }

        if others.isEmpty {
            listenForHandoff()
            return false
        }
        if launchedByLaunchd {
            // Ask the manual copy to step aside.
            DistributedNotificationCenter.default().postNotificationName(
                handoff, object: nil, userInfo: nil, deliverImmediately: true)
            listenForHandoff()
            return false
        }
        return true
    }

    private static func listenForHandoff() {
        _ = DistributedNotificationCenter.default().addObserver(
            forName: handoff, object: nil, queue: .main
        ) { _ in
            guard !launchedByLaunchd else { return }
            let bundleID = Bundle.main.bundleIdentifier ?? ""
            // Only step aside if another copy really exists.
            guard NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).count > 1 else { return }
            AppDelegate.allowTerminate = true
            NSApp.terminate(nil)
        }
    }
}
