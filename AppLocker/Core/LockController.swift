import AppKit

/// The brain: decides if an app is locked, hides it, shows the lock screen,
/// runs Touch ID, and brings the app back.
final class LockController {
    static let shared = LockController()

    private let settings = SettingsStore.shared
    private var policy: LockPolicy
    private let overlay = LockOverlayController()
    private var pendingApp: NSRunningApplication?
    private var isAuthenticating = false
    private let ownBundleID = Bundle.main.bundleIdentifier ?? ""

    private init() {
        policy = LockPolicy(gracePeriod: SettingsStore.shared.gracePeriod)
        overlay.model.onRetry = { [weak self] in self?.authenticate() }
        overlay.model.onCancel = { [weak self] in self?.cancel() }
    }

    // MARK: - Events from AppMonitor

    func handleActivated(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier, id != ownBundleID else { return }
        guard settings.isLocked(id) else { return }

        policy.gracePeriod = settings.gracePeriod
        if policy.isUnlocked(id, now: Date()) { return }

        app.hide()
        pendingApp = app
        overlay.show(appName: app.localizedName ?? id, icon: app.icon)
        authenticate()
    }

    func handleDeactivated(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier else { return }
        policy.touch(id, at: Date())
    }

    func handleTerminated(_ app: NSRunningApplication) {
        guard let id = app.bundleIdentifier else { return }
        policy.lock(id)
        if pendingApp?.processIdentifier == app.processIdentifier {
            pendingApp = nil
            overlay.hide()
        }
    }

    /// Sleep, screen lock, or "Lock all now".
    func lockAll() {
        policy.lockAll()
        ManagerSession.shared.lock()
        // Hide running locked apps so nothing is visible after wake;
        // clicking one later triggers Touch ID.
        for app in NSWorkspace.shared.runningApplications {
            if let id = app.bundleIdentifier, id != ownBundleID, settings.isLocked(id) {
                app.hide()
            }
        }
    }

    /// Called at startup in case a locked app is already in front.
    func checkFrontmost() {
        if let app = NSWorkspace.shared.frontmostApplication {
            handleActivated(app)
        }
    }

    // MARK: - Auth flow

    private func authenticate() {
        guard !isAuthenticating, let app = pendingApp, let id = app.bundleIdentifier else { return }
        isAuthenticating = true
        overlay.setAuthenticating(true)
        let name = app.localizedName ?? id

        Task { @MainActor in
            let ok = await AuthService.authenticate(reason: "unlock \(name)")
            self.isAuthenticating = false
            self.overlay.setAuthenticating(false)

            // The user may have switched to another locked app meanwhile.
            guard self.pendingApp?.processIdentifier == app.processIdentifier else { return }

            if ok {
                self.policy.markUnlocked(id, at: Date())
                self.pendingApp = nil
                self.overlay.hide()
                app.unhide()
                app.activate(options: [.activateAllWindows])
            } else {
                self.overlay.showFailed()
            }
        }
    }

    /// "Never mind": close the lock screen, keep the app hidden.
    private func cancel() {
        pendingApp?.hide()
        pendingApp = nil
        overlay.hide()
    }
}
