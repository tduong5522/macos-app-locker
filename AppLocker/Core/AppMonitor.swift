import AppKit

/// Listens to macOS events and forwards them to LockController.
final class AppMonitor {
    private var tokens: [NSObjectProtocol] = []

    func start(controller: LockController) {
        let center = NSWorkspace.shared.notificationCenter

        func runningApp(_ n: Notification) -> NSRunningApplication? {
            n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        }

        // An app opened, or came to the front → maybe lock it.
        for name in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { n in
                if let app = runningApp(n) { controller.handleActivated(app) }
            })
        }

        // You left an app → restart its grace period.
        tokens.append(center.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main
        ) { n in
            if let app = runningApp(n) { controller.handleDeactivated(app) }
        })

        // App quit → next launch needs Touch ID.
        tokens.append(center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { n in
            if let app = runningApp(n) { controller.handleTerminated(app) }
        })

        // Sleep / display sleep / fast user switch → lock everything.
        for name in [NSWorkspace.willSleepNotification,
                     NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                controller.lockAll()
            })
        }

        // Screen locked (Ctrl+Cmd+Q, hot corner, lid) → lock everything.
        tokens.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { _ in
            controller.lockAll()
        })
    }
}
